import Foundation

// MARK: - Rust-Backed Verse Annotations Store (ZERO Swift SQLite — 100% Rust `bayaan-db::RnAnnotationsDb`)

struct BayaanBookmarkRecord: Identifiable, Hashable {
    let id: String
    let verseKey: String
    let surahNumber: Int
    let ayahNumber: Int
    let createdAt: Int64
    let rewayahId: String
}

struct BayaanHighlightRecord: Identifiable, Hashable {
    let id: String
    let verseKey: String
    let surahNumber: Int
    let ayahNumber: Int
    let color: String
    let createdAt: Int64
    let rewayahId: String
}

struct BayaanNoteRecord: Identifiable, Hashable {
    let id: String
    let verseKey: String
    let surahNumber: Int
    let ayahNumber: Int
    let content: String
    let verseKeys: [String]
    let createdAt: Int64
    let updatedAt: Int64
    let rewayahId: String
}

final class BayaanAnnotationsStore {
    static let shared = BayaanAnnotationsStore()

    static let didChangeNotification = Notification.Name("BayaanAnnotationsStoreDidChange")

    private init() {}

    private func engine() -> BayaanEngine? {
        BayaanCoreEngineHost.shared.ensureEngine()
    }

    private func notifyChanged() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
        }
    }

    // MARK: - Bookmarks

    func getAllBookmarks() -> [BayaanBookmarkRecord] {
        guard let rows = try? engine()?.rnListBookmarks() else { return [] }
        return rows.map {
            BayaanBookmarkRecord(
                id: $0.id,
                verseKey: $0.verseKey,
                surahNumber: Int($0.surahNumber),
                ayahNumber: Int($0.ayahNumber),
                createdAt: $0.createdAt,
                rewayahId: $0.rewayahId
            )
        }
    }

    func setBookmarks(verseKeys: [String], bookmarked: Bool, rewayahId: String = "hafs") {
        try? engine()?.rnSetBookmarks(verseKeys: verseKeys, bookmarked: bookmarked, rewayahId: rewayahId)
        notifyChanged()
    }

    // MARK: - Highlights

    func getHighlights(forSurah surah: Int) -> [String: String] {
        guard let rows = try? engine()?.rnGetHighlightsForSurah(surah: UInt16(max(1, min(114, surah)))) else {
            return [:]
        }
        var out: [String: String] = [:]
        out.reserveCapacity(rows.count)
        for row in rows {
            out[row.verseKey] = row.color
        }
        return out
    }

    func setHighlights(verseKeys: [String], color: String?, rewayahId: String = "hafs") {
        try? engine()?.rnSetHighlights(verseKeys: verseKeys, color: color, rewayahId: rewayahId)
        notifyChanged()
    }

    // MARK: - Notes

    func getNote(forVerse verseKey: String) -> BayaanNoteRecord? {
        guard let n = try? engine()?.rnGetNote(verseKey: verseKey) else { return nil }
        return BayaanNoteRecord(
            id: n.id,
            verseKey: n.verseKey,
            surahNumber: Int(n.surahNumber),
            ayahNumber: Int(n.ayahNumber),
            content: n.content,
            verseKeys: n.verseKeys,
            createdAt: n.createdAt,
            updatedAt: n.updatedAt,
            rewayahId: n.rewayahId
        )
    }

    func getNoteVerseKeys(forSurah surah: Int) -> Set<String> {
        guard let keys = try? engine()?.rnGetNoteKeysForSurah(surah: UInt16(max(1, min(114, surah)))) else {
            return []
        }
        return Set(keys)
    }

    func saveNote(verseKey: String, verseKeys: [String], content: String, rewayahId: String = "hafs") {
        try? engine()?.rnSaveNote(verseKey: verseKey, verseKeys: verseKeys, content: content, rewayahId: rewayahId)
        notifyChanged()
    }

    func deleteNote(forVerse verseKey: String) {
        try? engine()?.rnDeleteNote(verseKey: verseKey)
        notifyChanged()
    }
}
