import BayaanCoreModels

/// One reader's own spelling, shown under the group of the Readings section that reader belongs to
/// (`WordReadingsSection.tsx`, `ownLines`).
struct MemberReadingLine: Hashable, Sendable {
    let rewayah: RewayahId
    let text: String

    /// The members of `group` whose text is not the group's, in member order. A reading of one reader
    /// whose text is the group's gets no second, identical line.
    static func lines(of group: WordReadingGroupModel, in slot: WordReadingSlotModel) -> [MemberReadingLine] {
        let lines = group.members.compactMap { member -> MemberReadingLine? in
            guard let text = slot.memberOverrides.first(where: { $0.rewayah == member })?.ownText else {
                return nil
            }
            return MemberReadingLine(rewayah: member, text: text)
        }
        if group.members.count == 1, lines.first?.text == group.text {
            return []
        }
        return lines
    }
}
