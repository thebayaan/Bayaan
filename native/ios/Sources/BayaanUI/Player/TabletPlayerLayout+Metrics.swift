import BayaanCoreModels
import SwiftUI

// MARK: - Exact iPad Player Metrics (`tablet/playerMetrics.ts` 1:1)

/// Unscaled point metrics for the iPad full player (`audio_contract_reference.json:825-840`):
/// - `medium (< 900pt)`: single reading column + floating `TransportCard` at bottom.
/// - `expanded (900..<1280pt)` & `large (>= 1280pt)`: leading `NowPlayingColumn` + trailing switchable pane.
public enum TabletPlayerMetrics {
    public static let expandedMinWidth: CGFloat = 900
    public static let largeMinWidth: CGFloat = 1280
    public static let readingColumnMax: CGFloat = 680
    public static let artMax: CGFloat = 420
    public static let columnChromeHeight: CGFloat = 420
    public static let topBarHeight: CGFloat = 52
    public static let wrapToolsBelowWidth: CGFloat = 500

    public static func pageMargin(windowWidth: CGFloat) -> CGFloat {
        if windowWidth >= largeMinWidth { return 40 }
        return windowWidth >= expandedMinWidth ? 32 : 24
    }

    public static func nowPlayingColumnWidth(windowWidth: CGFloat) -> CGFloat {
        (min(520, max(380, windowWidth * 0.4))).rounded()
    }

    public static func nowPlayingArtSize(
        columnWidth: CGFloat,
        margin: CGFloat,
        windowHeight: CGFloat
    ) -> CGFloat {
        floor(max(0, min(columnWidth - 2 * margin, artMax, windowHeight - columnChromeHeight)))
    }

    public static func artworkCornerRadius(size: CGFloat) -> CGFloat {
        min(20, max(8, size * 0.06))
    }
}

/// Switchable trailing pane in `TabletPlayerLayout` (`PlayerParts.tsx:53`).
public enum TabletPlayerPane: String, CaseIterable, Hashable, Sendable, Identifiable {
    case text
    case queue
    case reciters

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .text: return "Text"
        case .queue: return "Queue"
        case .reciters: return "Reciters"
        }
    }

    public func localizedTitle(
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        switch self {
        case .text:
            return BayaanPlayerStudyL10n.t("player:panes.text", engine: engine, language: language, en: "Text", ar: "النص")
        case .queue:
            return BayaanPlayerStudyL10n.t("player:panes.queue", engine: engine, language: language, en: "Queue", ar: "قائمة الانتظار")
        case .reciters:
            return BayaanPlayerStudyL10n.t("player:panes.reciters", engine: engine, language: language, en: "Reciters", ar: "القرّاء")
        }
    }
}
