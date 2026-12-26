import BayaanCoreModels

/// Book passages and the Hafs verses of the selection that they discuss.
struct IrabBookGroup: Identifiable, Equatable {
    var id: String { verseKeys.map(\.keyString).joined(separator: ",") }
    let verseKeys: [VerseKey]
    var books: [IrabBookPassagesModel]
}

enum IrabBookGroups {
    /// Every passage of several verses once (`mergeBookPassages`): it goes into the group of exactly the
    /// verses that have it, and groups, books and passages keep the order in which they first appear.
    static func merge(_ parts: [(verseKey: VerseKey, books: [IrabBookPassagesModel])]) -> [IrabBookGroup] {
        var versesOf: [UInt32: [VerseKey]] = [:]
        for part in parts {
            for passage in part.books.flatMap(\.passages) where versesOf[passage.id]?.contains(part.verseKey) != true {
                versesOf[passage.id, default: []].append(part.verseKey)
            }
        }
        var groups: [IrabBookGroup] = []
        var placed: Set<UInt32> = []
        for part in parts {
            for book in part.books {
                for passage in book.passages where placed.insert(passage.id).inserted {
                    add(passage, of: book, verseKeys: versesOf[passage.id] ?? [part.verseKey], to: &groups)
                }
            }
        }
        return groups
    }

    private static func add(
        _ passage: IrabPassageModel,
        of book: IrabBookPassagesModel,
        verseKeys: [VerseKey],
        to groups: inout [IrabBookGroup]
    ) {
        let group: Int
        if let known = groups.firstIndex(where: { $0.verseKeys == verseKeys }) {
            group = known
        } else {
            groups.append(IrabBookGroup(verseKeys: verseKeys, books: []))
            group = groups.count - 1
        }
        let known = groups[group].books.firstIndex { $0.bookId == book.bookId }
        let shown = IrabBookPassagesModel(
            bookId: book.bookId,
            bookNameAr: book.bookNameAr,
            authorAr: book.authorAr,
            passages: (known.map { groups[group].books[$0].passages } ?? []) + [passage]
        )
        if let known {
            groups[group].books[known] = shown
        } else {
            groups[group].books.append(shown)
        }
    }
}

/// The groups of a selection of several verses, read once per selection.
final class IrabBookGroupsCache {
    private var verseKeys: [VerseKey] = []
    private var groups: [IrabBookGroup] = []

    func groups(of keys: [VerseKey], books: (VerseKey) -> [IrabBookPassagesModel]) -> [IrabBookGroup] {
        if keys != verseKeys {
            groups = IrabBookGroups.merge(keys.map { (verseKey: $0, books: books($0)) })
            verseKeys = keys
        }
        return groups
    }
}

/// A long book page starts cut, with Read more.
enum IrabPassageCut {
    static let limit = 700

    static func isLong(_ text: String) -> Bool {
        text.utf16.count > limit
    }

    /// The whole text, or the whole characters within its first `limit` UTF-16 units.
    static func shown(_ text: String, open: Bool) -> String {
        guard !open, isLong(text) else { return text }
        var units = 0
        var end = text.startIndex
        for index in text.indices {
            units += text[index].utf16.count
            if units > limit { break }
            end = text.index(after: index)
        }
        return String(text[..<end]) + "…"
    }
}
