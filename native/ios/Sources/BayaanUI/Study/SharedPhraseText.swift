import BayaanCoreModels
import Foundation

/// Text of a shared phrase: the words it covers in its own source verse, read from the mushaf of the
/// rewayah the sheet shows (`components/sheets/similarVersePhrase.ts`).
public enum SharedPhraseText {
    /// One word slot of the source verse. Every rewayah keeps the Hafs positions.
    public struct Slot: Hashable, Sendable {
        public let position: UInt16
        public let text: String

        public init(position: UInt16, text: String) {
            self.position = position
            self.text = text
        }
    }

    public static func join(
        slots: [Slot],
        sourceVerse: VerseKey,
        from: UInt16,
        to: UInt16,
        rewayah: RewayahId
    ) -> String {
        // The mushaf splits word 3 of 2:181 into two slots, so later phrase positions are one lower.
        let shift: UInt16 = sourceVerse == VerseKey(surah: 2, ayah: 181) && from > 3 ? 1 : 0
        guard from <= to else { return "" }
        let range = (from + shift)...(to + shift)
        let texts = slots.filter { range.contains($0.position) }.map(\.text)
        guard rewayah != .hafs else { return texts.joined(separator: " ") }
        // A rewayah's own verse marker inside a Hafs range would mix two numberings.
        return texts
            .map { $0.replacingOccurrences(of: "\\s*\u{06DD}[\u{0660}-\u{0669}]+$", with: "", options: .regularExpression) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
