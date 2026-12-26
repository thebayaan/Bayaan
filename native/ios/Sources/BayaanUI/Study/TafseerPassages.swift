import BayaanCoreModels
import Foundation

/// The tafsir of a page whose verse holds words of one or more Hafs verses
/// (`verseUnitScreens.ts`, `distinctTafseerResults`).
enum TafseerPassages {
    static func hasText(_ passage: VerseTafseerModel) -> Bool {
        !passage.sections.isEmpty
            || !passage.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !passage.rawHtml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Every different passage once, in order. Several passages become one text in which each follows its
    /// own heading. Without any text the first result is returned, so the screen can say that there is none.
    ///
    /// `rewayahVerse` is the page's verse in a rewayah other than Hafs. A passage is filed under Hafs
    /// verses, so there a single one gets a heading too when it is not simply that verse (`tafseerBadge`),
    /// and the result names no verse range of its own, which the screen would show without "Hafs".
    static func joined(
        _ results: [VerseTafseerModel],
        rewayahVerse: String? = nil,
        heading: (_ first: VerseKey, _ last: VerseKey) -> String
    ) -> VerseTafseerModel? {
        var seen = Set<[UInt16]>()
        let passages = results.filter {
            hasText($0) && seen.insert([$0.surahNumber, $0.fromAyah, $0.toAyah]).inserted
        }
        guard let first = passages.first, let last = passages.last else { return results.first }
        let namesAnotherVerse = rewayahVerse.map {
            first.fromAyah != first.toAyah || "\(first.surahNumber):\(first.fromAyah)" != $0
        } ?? false
        guard passages.count > 1 || namesAnotherVerse else { return first }
        let sections = passages.flatMap { passage -> [TafseerSectionNodeModel] in
            let title = heading(
                VerseKey(surah: passage.surahNumber, ayah: passage.fromAyah),
                VerseKey(surah: passage.surahNumber, ayah: passage.toAyah)
            )
            return [.heading(text: title)] + self.sections(of: passage)
        }
        return VerseTafseerModel(
            editionId: first.editionId,
            editionName: first.editionName,
            authorName: first.authorName,
            language: first.language,
            direction: first.direction,
            surahNumber: first.surahNumber,
            fromAyah: first.fromAyah,
            toAyah: rewayahVerse == nil ? last.toAyah : first.fromAyah,
            groupVerseKey: first.groupVerseKey,
            rawHtml: passages.map(\.rawHtml).joined(separator: "\n"),
            plainText: passages.map(\.plainText).joined(separator: "\n\n"),
            sections: sections
        )
    }

    private static func sections(of passage: VerseTafseerModel) -> [TafseerSectionNodeModel] {
        guard passage.sections.isEmpty else { return passage.sections }
        let text = passage.rawHtml.isEmpty ? passage.plainText : passage.rawHtml
        return TafseerTextFormatter.parseBlocks(text).map { block in
            switch block {
            case .heading(let text): return .heading(text: text)
            case .paragraph(let text): return .paragraph(text: text)
            case .quranQuote(let text): return .quote(text: text)
            }
        }
    }
}
