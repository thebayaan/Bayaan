import BayaanCoreModels

/// One reader's own spelling, shown under the group of the Readings section that reader belongs to
/// (`WordReadingsSection.tsx`, `ownLines`).
struct MemberReadingLine: Hashable, Sendable {
    let rewayah: RewayahId
    let text: String
    /// UTF-16 offsets in `text` of the silah marks.
    var silahIndices: [UInt16] = []

    /// The members of `group` whose text is not the group's, in member order. A reading of one reader
    /// whose text is the group's gets no second, identical line. `mushafText` is how the mushaf of
    /// `current` writes the word when the section does not show it otherwise.
    static func lines(
        of group: WordReadingGroupModel,
        in slot: WordReadingSlotModel,
        current: RewayahId? = nil,
        mushafText: String? = nil
    ) -> [MemberReadingLine] {
        let lines = group.members.compactMap { member -> MemberReadingLine? in
            if let line = ownLine(of: member, in: slot) { return line }
            guard member == current, let mushafText else { return nil }
            return MemberReadingLine(rewayah: member, text: mushafText)
        }
        if group.members.count == 1, lines.first?.text == group.text {
            return []
        }
        return lines
    }

    /// The group's text and whose mushaf font draws it: Hafs's for a group that reads as Hafs, else its
    /// first member's. Silah is marked only when the text is that member's own, so it never looks like a
    /// silah every reader of the group reads.
    static func groupLine(of group: WordReadingGroupModel, in slot: WordReadingSlotModel) -> MemberReadingLine {
        let first = group.members.first
        let own = first.flatMap { ownLine(of: $0, in: slot) }
        return MemberReadingLine(
            rewayah: group.kind == .asHafs ? .hafs : first ?? .hafs,
            text: group.text,
            silahIndices: own?.text == group.text ? own?.silahIndices ?? [] : []
        )
    }

    /// The text split into silah marks (`marked`) and the rest.
    var runs: [MarkedTextRun] {
        MarkedTextRun.runs(of: text, marks: silahIndices.map { (from: Int($0), to: Int($0) + 1) })
    }

    private static func ownLine(of member: RewayahId, in slot: WordReadingSlotModel) -> MemberReadingLine? {
        guard let override = slot.memberOverrides.first(where: { $0.rewayah == member }),
              let text = override.ownText
        else { return nil }
        return MemberReadingLine(rewayah: member, text: text, silahIndices: override.silahIndices)
    }
}
