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

    /// What the root view asks of the reader when it opens a verse or a surah itself.
    static func readerTarget(
        _ verseKey: VerseKey,
        page: UInt16?,
        readingMode: MushafReadingMode,
        savedRewayah: RewayahId? = nil,
        savedAnchor: String? = nil,
        flashWords: [UInt16] = [],
        asSurahStart: Bool = false,
        playerOptions: MushafPlayerOptionsRequest? = nil
    ) -> MushafDeepLinkTarget {
        MushafDeepLinkTarget(
            page: page,
            verseKey: readerVerse(verseKey, asSurahStart: asSurahStart, page: page, readingMode: readingMode),
            anchor: savedAnchor,
            rewayahHint: savedRewayah,
            flashWords: flashWords,
            surahId: asSurahStart ? verseKey.surah : nil,
            playerOptions: playerOptions
        )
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

    /// A recitation link for a reciter that the catalogue does not have changes nothing
    /// (`app/reciter/[slug]/[surah].tsx`).
    static func isUnknownRecitation(
        _ destination: BayaanDeepLinkDestination,
        hasReciter: (String) -> Bool
    ) -> Bool {
        guard case let .reciter(slug, surah, _, _) = destination, surah != nil else { return false }
        let trimmed = slug.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "browse" else { return false }
        return !hasReciter(trimmed)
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
