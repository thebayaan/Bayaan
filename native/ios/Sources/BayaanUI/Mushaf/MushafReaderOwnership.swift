import Foundation

/// The reader that holds what only one reader at a time sets: keep-awake, the orientation lock and the
/// recitation controller's view of the screen. A reader rebuilt by a link appears before the one it
/// replaces disappears, so the old one must not clear what the new one has just set.
@MainActor
enum MushafReaderOwnership {
    private static var owner: UUID?

    static func take(_ reader: UUID) {
        owner = reader
    }

    /// `true` when `reader` still holds it and so has to clear it; a reader taken over clears nothing.
    static func release(_ reader: UUID) -> Bool {
        guard owner == reader else { return false }
        owner = nil
        return true
    }
}
