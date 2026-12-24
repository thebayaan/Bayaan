import BayaanCoreModels

/// One block of the quick jump's surah list: the surahs under one juz heading, or all of them.
struct QuickJumpSurahSection: Identifiable, Equatable, Sendable {
    /// `nil` in revelation order, which has no juz headings.
    let juz: UInt8?
    var surahIds: [UInt16]

    var id: UInt8 { juz ?? 0 }

    /// The rows Rust builds for the surah lists, grouped under their juz headings.
    static func sections(of items: [SurahListRowModel]) -> [QuickJumpSurahSection] {
        var sections: [QuickJumpSurahSection] = []
        for item in items {
            switch item {
            case let .juzHeader(juz, _, _, _, _):
                sections.append(QuickJumpSurahSection(juz: juz, surahIds: []))
            case let .surahRow(surahIds, _, _, _):
                if sections.isEmpty {
                    sections.append(QuickJumpSurahSection(juz: nil, surahIds: []))
                }
                sections[sections.count - 1].surahIds += surahIds
            }
        }
        return sections
    }
}
