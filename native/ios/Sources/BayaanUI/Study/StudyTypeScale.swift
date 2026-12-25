import CoreGraphics

/// Roles of the type ramp whose size RN sets apart on a tablet (`WordCard.tsx`, `word-study/styles.ts`).
@MainActor
enum StudyTypeScale {
    /// Titles and buttons.
    static var callout: CGFloat { BayaanScale.ms(BayaanScale.isTablet ? 15 : 14) }
    /// Tags.
    static var caption: CGFloat { BayaanScale.ms(BayaanScale.isTablet ? 12 : 11) }
}
