import BayaanCoreModels
import SwiftUI

/// Decisions behind `BayaanRootView`'s links, reader opening and theme sync.
enum RootLinks {
    /// The verse that the reader scrolls to and flashes. A surah that was opened without an ayah
    /// flashes nothing (`hooks/useMushafOpenTarget.ts`), but the verse list needs the verse to find
    /// a surah that starts further down its page.
    static func readerVerse(
        _ verseKey: VerseKey,
        asSurahStart: Bool,
        page: UInt16?,
        readingMode: MushafReadingMode
    ) -> VerseKey? {
        asSurahStart && page != nil && readingMode != .verseByVerse ? nil : verseKey
    }

    /// A share arrives twice on a cold launch: from the App Group mailbox and as the launch link.
    /// The second one must not close the sheet that the first one opened.
    static func isConsumedShare(
        _ destination: BayaanDeepLinkDestination,
        hasPending: () -> Bool
    ) -> Bool {
        guard case .shareExtensionHandoff = destination else { return false }
        return !hasPending()
    }

    /// The theme to save when the four-case mode changes, or nil when the current theme already
    /// fits it. The Mushaf settings report a theme's mode as `ReadingThemeId.mappedThemeMode`, which
    /// can differ from `BayaanReadingTheme.themeMode`.
    static func readingTheme(
        for mode: BayaanThemeMode,
        current: BayaanReadingTheme
    ) -> BayaanReadingTheme? {
        if ReadingThemeId.fromId(current.rawValue)?.mappedThemeMode == mode { return nil }
        if current.isDark == (mode.preferredColorScheme == .dark) { return nil }
        return BayaanReadingTheme(rawValue: mode.readingThemeID.rawValue)
    }
}
