import Foundation

/// Immutable verse payload passed across the `ShareCardPresenter` seam.
///
/// Decouples M2 (`VerseActionsSheetView`) from M7 (`ShareCardRenderer` / Share Studio):
/// M2 invokes `ShareCardPresenter`, which defaults to a system text share sheet and is
/// transparently upgraded to the full image Share Card Studio in M7 with zero circular dependency.
public struct ShareCardPresentationRequest: Hashable, Codable, Sendable {
    public let surahNumber: UInt16
    public let surahName: String
    public let ayahStart: UInt16
    public let ayahEnd: UInt16
    public let arabicText: String
    public let translationText: String?
    public let rewayah: RewayahId
    public let readingThemeId: String

    public init(
        surahNumber: UInt16,
        surahName: String,
        ayahStart: UInt16,
        ayahEnd: UInt16? = nil,
        arabicText: String,
        translationText: String? = nil,
        rewayah: RewayahId = .hafs,
        readingThemeId: String = BayaanReadingTheme.cream.rawValue
    ) {
        self.surahNumber = surahNumber
        self.surahName = surahName
        self.ayahStart = ayahStart
        self.ayahEnd = max(ayahStart, ayahEnd ?? ayahStart)
        self.arabicText = arabicText
        self.translationText = translationText
        self.rewayah = rewayah
        self.readingThemeId = readingThemeId
    }

    public var citation: String {
        if ayahStart == ayahEnd {
            return "\(surahName) (\(surahNumber):\(ayahStart))"
        }
        return "\(surahName) (\(surahNumber):\(ayahStart)-\(ayahEnd))"
    }
}

/// Decoupling seam between M2 Verse Actions and M7 Share Card Studio (`MILESTONE_PLANS.md` M-6).
public protocol ShareCardPresenter: AnyObject, Sendable {
    /// Formats a clean plain-text share payload (used by system share sheets or text-only fallback).
    func formattedShareText(for request: ShareCardPresentationRequest) -> String

    /// Presents the share UI for `request` (system text share sheet in M2, upgraded to Share Studio in M7).
    @MainActor
    func presentShare(for request: ShareCardPresentationRequest)
}

/// Minimal default `ShareCardPresenter` used before M7's full Share Card Studio is plugged in.
public final class SystemTextShareCardPresenter: ShareCardPresenter, @unchecked Sendable {
    private let onPresentText: @MainActor @Sendable (String, ShareCardPresentationRequest) -> Void

    public init(
        onPresentText: @escaping @MainActor @Sendable (String, ShareCardPresentationRequest) -> Void = { _, _ in }
    ) {
        self.onPresentText = onPresentText
    }

    public func formattedShareText(for request: ShareCardPresentationRequest) -> String {
        var lines: [String] = []
        let trimmedArabic = request.arabicText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedArabic.isEmpty {
            lines.append(trimmedArabic)
        }
        if let translation = request.translationText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !translation.isEmpty {
            lines.append(translation)
        }
        let suffix = request.rewayah == .hafs
            ? "— \(request.citation)"
            : "— \(request.citation) · \(request.rewayah.displayNameEn)"
        lines.append(suffix)
        return lines.joined(separator: "\n\n")
    }

    @MainActor
    public func presentShare(for request: ShareCardPresentationRequest) {
        let text = formattedShareText(for: request)
        onPresentText(text, request)
    }
}
