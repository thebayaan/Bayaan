import BayaanCoreModels

/// A surah picked in "Go to surah". The continuous list scrolls to its heading, not only to its page.
public struct ReadingListSurahJump: Equatable, Sendable {
    public let surah: UInt16
    /// Page the surah starts on.
    public let page: UInt16
    /// Differs from jump to jump, so that the same surah can be asked for again.
    public let nonce: UInt64

    public init(surah: UInt16, page: UInt16, nonce: UInt64) {
        self.surah = surah
        self.page = page
        self.nonce = nonce
    }
}

/// What is being recited. The list lights its rows and follows it each time it changes.
struct ReadingListRecitation: Equatable, Sendable {
    /// First Hafs verse being recited, `nil` when nothing is.
    var verse: VerseKey?
    /// The player's timing entry. It moves on inside a Hafs verse that the rewayah divides.
    var entry: MappedAyahTimingModel? = nil
    /// The reader is reciting to the app, in the player's place (RN `ReadingPageView.tsx`).
    var isReader = false

    /// The recited verses among `rows`, by the rules of the mushaf pages.
    func band(
        rows: [VerseByVerseRowItem],
        rewayah: RewayahId,
        mapping: SurahTimingMappingModel?,
        sessionVerseKeys: [String]
    ) -> MushafVerseBand {
        ReadingListTargets.shownVerses(rows, rewayah: rewayah)
            .playing(verse, entry: entry, mapping: mapping, sessionVerseKeys: sessionVerseKeys)
    }
}

extension VerseByVerseRowItem {
    /// Whether the row has words of the Hafs verse. A rewayah's verse can hold several (Warsh 2:1).
    func holds(_ verse: VerseKey?) -> Bool {
        verse.map(hafsKeys.contains) ?? false
    }

    /// Whether the row is the verse a search or a link flashes: `unitKey` in the numbering of the rewayah,
    /// else every row with words of the Hafs verse.
    func isFlashed(verse: VerseKey?, unitKey flashed: String?) -> Bool {
        guard let flashed, let unitKey else { return holds(verse) }
        return verse != nil && unitKey == flashed
    }

    func holds(anyOf verses: Set<VerseKey>) -> Bool {
        hafsKeys.contains(where: verses.contains)
    }
}

/// The word-by-word grid of one Hafs verse of a row (RN `UnitRowWordByWord`).
struct ReadingListWordGrid: Identifiable, Equatable, Sendable {
    let verseKey: VerseKey
    var words: [WbwWord]

    var id: String { verseKey.keyString }

    static func grids(of words: [WbwWord]) -> [ReadingListWordGrid] {
        var grids: [ReadingListWordGrid] = []
        for word in words {
            if grids.last?.verseKey == word.verseKey {
                grids[grids.count - 1].words.append(word)
            } else {
                grids.append(ReadingListWordGrid(verseKey: word.verseKey, words: [word]))
            }
        }
        return grids
    }
}

/// Which rows of the list carry a note. A note saved on one of the verses that a rewayah divides a Hafs
/// verse into is that verse's alone (Rust `unit_annotations_for_surah`, RN `notedUnitKeys`).
struct ReadingListNotes: Equatable, Sendable {
    /// Hafs verses with a note.
    private let notedVerses: Set<VerseKey>
    /// Noted verses of the rewayah, for each surah that had to be asked about.
    private var unitKeys: [UInt16: Set<String>] = [:]

    /// - Parameter marks: the marks of one surah in the rewayah on screen; read only for a surah with a
    ///   noted Hafs verse that the rewayah divides.
    init(
        rows: [VerseByVerseRowItem],
        notedVerses: Set<VerseKey>,
        marks: (UInt16) throws -> [UnitAnnotationMarksModel]
    ) {
        self.notedVerses = notedVerses
        let divided = rows.filter { !Self.sharing($0, noted: notedVerses).isEmpty }
        for surah in Set(divided.map(\.verseKey.surah)) {
            guard let read = try? marks(surah) else { continue }
            unitKeys[surah] = Set(read.filter { !$0.noteIds.isEmpty }.map(\.unitKey))
        }
    }

    func isNoted(_ row: VerseByVerseRowItem) -> Bool {
        guard row.holds(anyOf: notedVerses) else { return false }
        // With none of the sharing verses marked, the note cannot be placed: every part keeps the icon.
        guard let unitKey = row.unitKey, let marked = unitKeys[row.verseKey.surah],
              !marked.isDisjoint(with: Self.sharing(row, noted: notedVerses))
        else { return true }
        return marked.contains(unitKey)
    }

    /// The verses sharing the row's noted Hafs verses; empty when one of those is the row's alone.
    private static func sharing(_ row: VerseByVerseRowItem, noted: Set<VerseKey>) -> Set<String> {
        var holders: Set<String> = []
        for key in row.hafsKeys where noted.contains(key) {
            guard let shared = row.sharedTranslations.first(where: { $0.hafsKey == key }) else { return [] }
            holders.formUnion(shared.unitKeys)
        }
        return holders
    }
}

/// Which row of the reading list is shown first, and which rows are marked.
enum ReadingListTargets {
    /// The rows as verses of `rewayah`, for the rules the mushaf pages use.
    static func shownVerses(_ rows: [VerseByVerseRowItem], rewayah: RewayahId) -> MushafShownVerses {
        guard rewayah != .hafs else { return MushafShownVerses(rewayah: rewayah) }
        let units = rows.compactMap { row -> VerseUnitModel? in
            guard let key = row.unitKey else { return nil }
            // Rows are matched by their verse key, not by word ids: the range is left empty.
            return VerseUnitModel(
                rewayah: rewayah,
                surah: row.verseKey.surah,
                ayah: row.rewayahAyah ?? row.verseKey.ayah,
                key: key,
                index: 0,
                firstWordId: 1,
                lastWordId: 0,
                hafsKeys: row.hafsKeys.map(\.keyString),
                anchorKey: key
            )
        }
        return MushafShownVerses(rewayah: rewayah, units: units)
    }

    /// Whether `band` covers `row`. The unnumbered basmala is no verse and is never tinted.
    static func isLit(_ row: VerseByVerseRowItem, in band: MushafVerseBand) -> Bool {
        !row.isUnnumberedBasmala && band.contains(unitKey: row.unitKey, verseKey: row.verseKey)
    }

    /// The row a recitation is followed to: the first one lit, else the row holding the verse.
    static func followedRowIndex(
        in rows: [VerseByVerseRowItem],
        band: MushafVerseBand,
        verse: VerseKey?
    ) -> Int? {
        if let lit = rows.firstIndex(where: { isLit($0, in: band) }) { return lit }
        guard let verse, let rowId = VerseByVerseView.targetRowId(for: verse, in: rows) else { return nil }
        return rows.firstIndex { $0.id == rowId }
    }

    /// Row carrying the heading of `surah`; in some rewayat that is the unnumbered basmala.
    static func surahStartRowKey(_ surah: UInt16, in rows: [VerseByVerseRowItem]) -> String? {
        rows.first { $0.isSurahStart && $0.verseKey.surah == surah }?.rowKey
    }

    /// Row a jump to `page` puts at the top of the continuous list.
    static func startRowKey(
        page: UInt16,
        rows: [VerseByVerseRowItem],
        searchVerse: VerseKey?,
        searchUnitKey: String? = nil,
        surahJump: ReadingListSurahJump?,
        recitedBand: MushafVerseBand = .empty,
        followedVerse: VerseKey?
    ) -> String? {
        if let searchVerse {
            return VerseByVerseView.targetRowId(for: searchVerse, unitKey: searchUnitKey, in: rows)
                ?? rows.first?.rowKey
        }
        if let surahJump, surahJump.page == page,
           let start = surahStartRowKey(surahJump.surah, in: rows) {
            return start
        }
        let followed = followedRowIndex(in: rows, band: recitedBand, verse: followedVerse)
        return followed.map { rows[$0].rowKey } ?? rows.first?.rowKey
    }

    /// The word grid takes the place of the verse line (RN `VerseItem.tsx`).
    static func showsWordGrid(inlineWords: Bool, row: VerseByVerseRowItem) -> Bool {
        inlineWords && !row.wbwWords.isEmpty
    }

    /// The word to mark in the grid of `verse`: the one whose Word Study is open (RN `VerseItem.tsx`), else
    /// the one being recited.
    static func markedWordPosition(
        of verse: VerseKey,
        in row: VerseByVerseRowItem,
        hit: SelectedVerseHit?,
        timedVerse: VerseKey?,
        // Read only for the timed verse: the other grids are not to be redrawn as the recitation moves on.
        timedPosition: @autoclosure () -> UInt16?
    ) -> UInt16? {
        if let hit, hit.initialScreen == .words, let position = hit.wordPosition, hit.verseKey == verse,
           // The unnumbered basmala has Hafs 1:1's words, and its Word Study is that word's alone.
           hit.wordStudyOnly == row.isUnnumberedBasmala {
            return position
        }
        return verse == timedVerse ? timedPosition() : nil
    }

    /// Whether the notice over a rewayah's word grid names the Hafs verse (RN `wordByWordNotice`):
    /// always, unless the grid is the whole of the row's own verse.
    static func noticeNamesHafsVerse(_ verse: VerseKey, row: VerseByVerseRowItem, wordsAreCut: Bool) -> Bool {
        wordsAreCut || row.hafsKeys.count != 1 || row.unitKey != verse.keyString
    }
}
