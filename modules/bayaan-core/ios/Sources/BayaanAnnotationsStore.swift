import Foundation
import SQLite3

// MARK: - Pure Native SQLite Persistence for Verse Annotations (`Documents/SQLite/verse-annotations.db`)
// Exact 1:1 schema & write-queue parity with `services/database/VerseAnnotationDatabaseService.ts`.

struct BayaanBookmarkRecord: Equatable {
    let id: String
    let verseKey: String
    let surahNumber: Int
    let ayahNumber: Int
    let createdAt: Int64
    let rewayahId: String
}

struct BayaanHighlightRecord: Equatable {
    let id: String
    let verseKey: String
    let surahNumber: Int
    let ayahNumber: Int
    let color: String
    let createdAt: Int64
    let rewayahId: String
}

struct BayaanNoteRecord: Equatable {
    let id: String
    let verseKey: String
    let surahNumber: Int
    let ayahNumber: Int
    let content: String
    let createdAt: Int64
    let updatedAt: Int64
    let verseKeys: String?
    let rewayahId: String
}

final class BayaanAnnotationsStore {
    static let shared = BayaanAnnotationsStore()

    private let queue = DispatchQueue(label: "com.bayaan.core.annotations.sqlite")
    private var db: OpaquePointer?

    private init() {}

    deinit {
        if let db { sqlite3_close(db) }
    }

    private func ensureOpenLocked() -> OpaquePointer? {
        if let db { return db }
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = docs.appendingPathComponent("SQLite", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dbURL = dir.appendingPathComponent("verse-annotations.db")

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(dbURL.path, &handle, flags, nil) == SQLITE_OK, let opened = handle else {
            if let handle { sqlite3_close(handle) }
            return nil
        }
        sqlite3_busy_timeout(opened, 3000)
        sqlite3_exec(opened, "PRAGMA journal_mode = WAL;", nil, nil, nil)
        ensureSchemaLocked(opened)
        self.db = opened
        return opened
    }

    private func ensureSchemaLocked(_ db: OpaquePointer) {
        let ddl = """
        CREATE TABLE IF NOT EXISTS bookmarks (
          id TEXT PRIMARY KEY,
          verse_key TEXT NOT NULL UNIQUE,
          surah_number INTEGER NOT NULL,
          ayah_number INTEGER NOT NULL,
          created_at INTEGER NOT NULL,
          rewayah_id TEXT
        );
        CREATE INDEX IF NOT EXISTS idx_bookmarks_surah ON bookmarks(surah_number);

        CREATE TABLE IF NOT EXISTS notes (
          id TEXT PRIMARY KEY,
          verse_key TEXT NOT NULL,
          surah_number INTEGER NOT NULL,
          ayah_number INTEGER NOT NULL,
          content TEXT NOT NULL,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          verse_keys TEXT,
          rewayah_id TEXT
        );
        CREATE INDEX IF NOT EXISTS idx_notes_surah ON notes(surah_number);

        CREATE TABLE IF NOT EXISTS highlights (
          id TEXT PRIMARY KEY,
          verse_key TEXT NOT NULL UNIQUE,
          surah_number INTEGER NOT NULL,
          ayah_number INTEGER NOT NULL,
          color TEXT NOT NULL,
          created_at INTEGER NOT NULL,
          rewayah_id TEXT
        );
        CREATE INDEX IF NOT EXISTS idx_highlights_surah ON highlights(surah_number);
        """
        sqlite3_exec(db, ddl, nil, nil, nil)
    }

    private static func makeId() -> String {
        let ms = UInt64(Date().timeIntervalSince1970 * 1000)
        let rand = UInt64.random(in: 0..<UInt64(1_000_000_000))
        return String(ms, radix: 36) + String(rand, radix: 36)
    }

    private static func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    private static func parseSurahAyah(_ verseKey: String) -> (Int, Int) {
        let parts = verseKey.split(separator: ":")
        let s = parts.count >= 1 ? (Int(parts[0]) ?? 1) : 1
        let a = parts.count >= 2 ? (Int(parts[1]) ?? 1) : 1
        return (s, a)
    }

    // MARK: - Bookmarks

    func getAllBookmarks() -> [BayaanBookmarkRecord] {
        queue.sync {
            guard let db = ensureOpenLocked() else { return [] }
            let sql = "SELECT id, verse_key, surah_number, ayah_number, created_at, COALESCE(rewayah_id, 'hafs') FROM bookmarks ORDER BY created_at DESC"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            var out: [BayaanBookmarkRecord] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let id = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
                let vk = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
                let s = Int(sqlite3_column_int(stmt, 2))
                let a = Int(sqlite3_column_int(stmt, 3))
                let ts = sqlite3_column_int64(stmt, 4)
                let rew = sqlite3_column_text(stmt, 5).map { String(cString: $0) } ?? "hafs"
                out.append(BayaanBookmarkRecord(id: id, verseKey: vk, surahNumber: s, ayahNumber: a, createdAt: ts, rewayahId: rew))
            }
            return out
        }
    }

    func setBookmarks(verseKeys: [String], bookmarked: Bool, rewayahId: String = "hafs") {
        queue.sync {
            guard let db = ensureOpenLocked() else { return }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            for vk in verseKeys {
                if bookmarked {
                    let (s, a) = Self.parseSurahAyah(vk)
                    let sql = "INSERT OR IGNORE INTO bookmarks (id, verse_key, surah_number, ayah_number, created_at, rewayah_id) VALUES (?, ?, ?, ?, ?, ?)"
                    var stmt: OpaquePointer?
                    if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                        sqlite3_bind_text(stmt, 1, Self.makeId(), -1, transient)
                        sqlite3_bind_text(stmt, 2, vk, -1, transient)
                        sqlite3_bind_int(stmt, 3, Int32(s))
                        sqlite3_bind_int(stmt, 4, Int32(a))
                        sqlite3_bind_int64(stmt, 5, Self.nowMs())
                        sqlite3_bind_text(stmt, 6, rewayahId, -1, transient)
                        sqlite3_step(stmt)
                        sqlite3_finalize(stmt)
                    }
                } else {
                    let sql = "DELETE FROM bookmarks WHERE verse_key = ?"
                    var stmt: OpaquePointer?
                    if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                        sqlite3_bind_text(stmt, 1, vk, -1, transient)
                        sqlite3_step(stmt)
                        sqlite3_finalize(stmt)
                    }
                }
            }
        }
    }

    // MARK: - Highlights

    func getHighlights(forSurah surah: Int) -> [String: String] {
        queue.sync {
            guard let db = ensureOpenLocked() else { return [:] }
            let sql = "SELECT verse_key, color FROM highlights WHERE surah_number = ?"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int(stmt, 1, Int32(surah))
            var out: [String: String] = [:]
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let vk = sqlite3_column_text(stmt, 0).map({ String(cString: $0) }),
                   let col = sqlite3_column_text(stmt, 1).map({ String(cString: $0) }) {
                    out[vk] = col
                }
            }
            return out
        }
    }

    func setHighlights(verseKeys: [String], color: String?, rewayahId: String = "hafs") {
        queue.sync {
            guard let db = ensureOpenLocked() else { return }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            for vk in verseKeys {
                if let color, !color.isEmpty {
                    let (s, a) = Self.parseSurahAyah(vk)
                    let sql = """
                    INSERT INTO highlights (id, verse_key, surah_number, ayah_number, color, created_at, rewayah_id)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(verse_key) DO UPDATE SET color = excluded.color, rewayah_id = excluded.rewayah_id
                    """
                    var stmt: OpaquePointer?
                    if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                        sqlite3_bind_text(stmt, 1, Self.makeId(), -1, transient)
                        sqlite3_bind_text(stmt, 2, vk, -1, transient)
                        sqlite3_bind_int(stmt, 3, Int32(s))
                        sqlite3_bind_int(stmt, 4, Int32(a))
                        sqlite3_bind_text(stmt, 5, color, -1, transient)
                        sqlite3_bind_int64(stmt, 6, Self.nowMs())
                        sqlite3_bind_text(stmt, 7, rewayahId, -1, transient)
                        sqlite3_step(stmt)
                        sqlite3_finalize(stmt)
                    }
                } else {
                    let sql = "DELETE FROM highlights WHERE verse_key = ?"
                    var stmt: OpaquePointer?
                    if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                        sqlite3_bind_text(stmt, 1, vk, -1, transient)
                        sqlite3_step(stmt)
                        sqlite3_finalize(stmt)
                    }
                }
            }
        }
    }

    // MARK: - Notes

    func getNotes(forVerseKey verseKey: String) -> [BayaanNoteRecord] {
        queue.sync {
            guard let db = ensureOpenLocked() else { return [] }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            let sql = """
            SELECT id, verse_key, surah_number, ayah_number, content, created_at, updated_at, verse_keys, COALESCE(rewayah_id, 'hafs')
            FROM notes
            WHERE verse_key = ? OR (',' || COALESCE(verse_keys, '') || ',') LIKE ?
            ORDER BY created_at DESC
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, verseKey, -1, transient)
            sqlite3_bind_text(stmt, 2, "%," + verseKey + ",%", -1, transient)
            var out: [BayaanNoteRecord] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let id = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
                let vk = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
                let s = Int(sqlite3_column_int(stmt, 2))
                let a = Int(sqlite3_column_int(stmt, 3))
                let content = sqlite3_column_text(stmt, 4).map { String(cString: $0) } ?? ""
                let cAt = sqlite3_column_int64(stmt, 5)
                let uAt = sqlite3_column_int64(stmt, 6)
                let vks = sqlite3_column_text(stmt, 7).map { String(cString: $0) }
                let rew = sqlite3_column_text(stmt, 8).map { String(cString: $0) } ?? "hafs"
                out.append(BayaanNoteRecord(id: id, verseKey: vk, surahNumber: s, ayahNumber: a, content: content, createdAt: cAt, updatedAt: uAt, verseKeys: vks, rewayahId: rew))
            }
            return out
        }
    }

    func getNoteVerseKeys(forSurah surah: Int) -> Set<String> {
        queue.sync {
            guard let db = ensureOpenLocked() else { return [] }
            let sql = "SELECT verse_key, verse_keys FROM notes WHERE surah_number = ?"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int(stmt, 1, Int32(surah))
            var out: Set<String> = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let vk = sqlite3_column_text(stmt, 0).map({ String(cString: $0) }) {
                    out.insert(vk)
                }
                if let list = sqlite3_column_text(stmt, 1).map({ String(cString: $0) }), !list.isEmpty {
                    for part in list.split(separator: ",") {
                        out.insert(String(part))
                    }
                }
            }
            return out
        }
    }

    func saveNote(verseKey: String, verseKeys: [String], content: String, rewayahId: String = "hafs") {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let existing = getNotes(forVerseKey: verseKey)
        queue.sync {
            guard let db = ensureOpenLocked() else { return }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            let now = Self.nowMs()
            if let first = existing.first {
                let sql = "UPDATE notes SET content = ?, updated_at = ? WHERE id = ?"
                var stmt: OpaquePointer?
                if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                    sqlite3_bind_text(stmt, 1, trimmed, -1, transient)
                    sqlite3_bind_int64(stmt, 2, now)
                    sqlite3_bind_text(stmt, 3, first.id, -1, transient)
                    sqlite3_step(stmt)
                    sqlite3_finalize(stmt)
                }
            } else {
                let (s, a) = Self.parseSurahAyah(verseKey)
                let joined = verseKeys.count > 1 ? verseKeys.joined(separator: ",") : nil
                let sql = "INSERT INTO notes (id, verse_key, surah_number, ayah_number, content, created_at, updated_at, verse_keys, rewayah_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)"
                var stmt: OpaquePointer?
                if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                    sqlite3_bind_text(stmt, 1, Self.makeId(), -1, transient)
                    sqlite3_bind_text(stmt, 2, verseKey, -1, transient)
                    sqlite3_bind_int(stmt, 3, Int32(s))
                    sqlite3_bind_int(stmt, 4, Int32(a))
                    sqlite3_bind_text(stmt, 5, trimmed, -1, transient)
                    sqlite3_bind_int64(stmt, 6, now)
                    sqlite3_bind_int64(stmt, 7, now)
                    if let joined {
                        sqlite3_bind_text(stmt, 8, joined, -1, transient)
                    } else {
                        sqlite3_bind_null(stmt, 8)
                    }
                    sqlite3_bind_text(stmt, 9, rewayahId, -1, transient)
                    sqlite3_step(stmt)
                    sqlite3_finalize(stmt)
                }
            }
        }
    }

    func deleteNotes(forVerseKey verseKey: String) {
        queue.sync {
            guard let db = ensureOpenLocked() else { return }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            let sql = "DELETE FROM notes WHERE verse_key = ?"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, verseKey, -1, transient)
                sqlite3_step(stmt)
                sqlite3_finalize(stmt)
            }
        }
    }
}
