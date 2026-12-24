import AVFoundation
import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

public struct PlaylistTrackItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let surahId: UInt16
    public let surahName: String
    public let reciterId: String
    public let reciterName: String
    public let rewayahId: String
    public let audioUrl: String
    public let userRecitationId: String?

    public init(
        id: String = UUID().uuidString,
        surahId: UInt16,
        surahName: String,
        reciterId: String,
        reciterName: String,
        rewayahId: String,
        audioUrl: String,
        userRecitationId: String? = nil
    ) {
        self.id = id
        self.surahId = surahId
        self.surahName = surahName
        self.reciterId = reciterId
        self.reciterName = reciterName
        self.rewayahId = rewayahId
        self.audioUrl = audioUrl
        self.userRecitationId = userRecitationId
    }
}

public struct UserPlaylist: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public var name: String
    public var accentHex: UInt32
    public var items: [PlaylistTrackItem]
    public var updatedAtMs: Int64

    public var colorHexString: String {
        String(format: "#%06X", accentHex & 0x00FF_FFFF)
    }

    public init(
        id: String = UUID().uuidString,
        name: String,
        accentHex: UInt32 = 0x6366F1,
        items: [PlaylistTrackItem] = [],
        updatedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.id = id
        self.name = name
        self.accentHex = accentHex
        self.items = items
        self.updatedAtMs = updatedAtMs
    }
}

public struct LovedTrack: Codable, Hashable, Sendable, Identifiable {
    public var id: String {
        if let userRecitationId, !userRecitationId.isEmpty {
            return "upload-\(userRecitationId)"
        }
        return "\(reciterId)-\(surahId)-\(rewayahId)"
    }

    public let surahId: UInt16
    public let surahName: String
    public let reciterId: String
    public let reciterName: String
    public let rewayahId: String
    public let audioUrl: String
    public let lovedAtMs: Int64
    public let userRecitationId: String?

    public init(
        surahId: UInt16,
        surahName: String,
        reciterId: String,
        reciterName: String,
        rewayahId: String,
        audioUrl: String,
        lovedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        userRecitationId: String? = nil
    ) {
        self.surahId = surahId
        self.surahName = surahName
        self.reciterId = reciterId
        self.reciterName = reciterName
        self.rewayahId = rewayahId
        self.audioUrl = audioUrl
        self.lovedAtMs = lovedAtMs
        self.userRecitationId = userRecitationId
    }
}

public struct ListeningHistoryEntry: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let reciterId: String
    public let surahId: UInt16?
    public let rewayahId: String?
    public let audioUrl: String
    public let timestampMs: Int64

    public init(
        id: String,
        title: String,
        subtitle: String,
        reciterId: String,
        surahId: UInt16?,
        rewayahId: String?,
        audioUrl: String,
        timestampMs: Int64
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.reciterId = reciterId
        self.surahId = surahId
        self.rewayahId = rewayahId
        self.audioUrl = audioUrl
        self.timestampMs = timestampMs
    }
}

public struct UserAudioUpload: Codable, Hashable, Sendable, Identifiable {
    /// Legacy English sentinel value that must be resolved via localized i18n at display time.
    public static let personalRecordingSentinel = "Personal Recording"

    /// Resolves the localized label for an uploaded/personal recording without an assigned reciter.
    /// Checks verified i18n key `sheets:uploads.uploadedAudio` first, with verified AR/EN fallbacks.
    public static func localizedPersonalRecordingLabel(
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        if let engine, engine.currentLanguage() == language {
            let key = "sheets:uploads.uploadedAudio"
            let translated = engine.translateLocalized(key, localizeDigits: true)
            if !translated.isEmpty && translated != key && !translated.hasPrefix("sheets:") {
                return translated
            }
        }
        return language == .ar ? "تسجيل شخصي" : "Personal Recording"
    }

    public let id: String
    public var title: String
    public var originalFilename: String
    public var reciterName: String
    public var reciterId: String?
    public var customReciterId: String?
    public var surahId: UInt16?
    public var startAyah: UInt16?
    public var endAyah: UInt16?
    public var rewayahId: String
    public var style: String?
    public var uploadType: UserUploadTypeKind?
    public var category: UserUploadCategoryKind?
    public var recordingType: UploadRecordingTypeKind?
    public var durationMs: UInt64?
    public var isPersonal: Bool
    public var localFilename: String
    public let fileSizeBytes: UInt64
    public let createdAtMs: Int64

    public init(
        id: String = UUID().uuidString,
        title: String,
        reciterName: String = "",
        surahId: UInt16? = nil,
        startAyah: UInt16? = nil,
        endAyah: UInt16? = nil,
        rewayahId: String = "hafs",
        localFilename: String,
        fileSizeBytes: UInt64,
        createdAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        originalFilename: String? = nil,
        reciterId: String? = nil,
        customReciterId: String? = nil,
        style: String? = nil,
        uploadType: UserUploadTypeKind? = nil,
        category: UserUploadCategoryKind? = nil,
        recordingType: UploadRecordingTypeKind? = nil,
        durationMs: UInt64? = nil,
        isPersonal: Bool = true
    ) {
        self.id = id
        self.title = title
        self.originalFilename = originalFilename ?? localFilename
        self.reciterName = reciterName
        self.reciterId = reciterId
        self.customReciterId = customReciterId
        self.surahId = surahId
        self.startAyah = startAyah
        self.endAyah = endAyah
        self.rewayahId = rewayahId
        self.style = style
        self.uploadType = uploadType
        self.category = category
        self.recordingType = recordingType
        self.durationMs = durationMs
        self.isPersonal = isPersonal
        self.localFilename = localFilename
        self.fileSizeBytes = fileSizeBytes
        self.createdAtMs = createdAtMs
    }
}

/// Canonical 5-color highlight palette + Bookmark Teal (`0x5740BEBE` / `rgba(64,190,190,0.34)`).
public extension BayaanHighlightPalette {
    static let bookmarkTealARGB: UInt32 = 0x5740BEBE
    static let bookmarkTealColor = Color(red: 64.0 / 255.0, green: 190.0 / 255.0, blue: 190.0 / 255.0, opacity: 0.34)

    static let fiveHighlightHexes: [(name: String, hex: String, color: Color)] = [
        ("Yellow", "#FFF3B0", Color(red: 1.0, green: 243.0 / 255.0, blue: 176.0 / 255.0, opacity: 0.30)),
        ("Green", "#B8F0C0", Color(red: 184.0 / 255.0, green: 240.0 / 255.0, blue: 192.0 / 255.0, opacity: 0.30)),
        ("Blue", "#B0D4FF", Color(red: 176.0 / 255.0, green: 212.0 / 255.0, blue: 1.0, opacity: 0.30)),
        ("Orange", "#FFD4B0", Color(red: 1.0, green: 212.0 / 255.0, blue: 176.0 / 255.0, opacity: 0.30)),
        ("Purple", "#D4B0FF", Color(red: 212.0 / 255.0, green: 176.0 / 255.0, blue: 1.0, opacity: 0.30)),
    ]

    /// Solid swatch colors matching `HighlightContent.tsx` `44x44` circular swatches.
    static func swatchColor(for kind: HighlightColorKind) -> Color {
        switch kind {
        case .yellow: return Color(red: 1.0, green: 243.0 / 255.0, blue: 176.0 / 255.0)
        case .green: return Color(red: 184.0 / 255.0, green: 240.0 / 255.0, blue: 192.0 / 255.0)
        case .blue: return Color(red: 176.0 / 255.0, green: 212.0 / 255.0, blue: 1.0)
        case .orange: return Color(red: 1.0, green: 212.0 / 255.0, blue: 176.0 / 255.0)
        case .purple: return Color(red: 212.0 / 255.0, green: 176.0 / 255.0, blue: 1.0)
        }
    }
}
