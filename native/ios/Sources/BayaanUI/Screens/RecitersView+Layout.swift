import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Browse Screen Margins & Chip Wrapping (`BrowseReciters.tsx` `pageMargin` / `wrapChips`)

struct BrowseRecitersLayout: Equatable {
    static let expandedMinWidth: CGFloat = 900

    let isTablet: Bool
    /// Wide iPad windows wrap the chips, so that every qira'at teacher is visible.
    let wrapsChips: Bool

    init(isTablet: Bool, windowWidth: CGFloat) {
        self.isTablet = isTablet
        self.wrapsChips = isTablet && windowWidth >= Self.expandedMinWidth
    }

    /// Page margin on iPad; the phone keeps its own scaled margins.
    var tabletMargin: CGFloat { wrapsChips ? 32 : 24 }

    /// The breakpoint is about the window, and the screen beside the sidebar is narrower.
    /// Falls back to the width of the screen itself.
    @MainActor
    static func windowWidth(paneWidth: CGFloat) -> CGFloat {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        let window = scene?.keyWindow ?? scene?.windows.first
        return max(paneWidth, window?.bounds.width ?? 0)
        #else
        return paneWidth
        #endif
    }
}

// MARK: - Browse Screen Texts (`home:browse`)

enum BrowseRecitersText {
    static let defaultTitle = "Browse All"

    /// The caller's own title, then the rewayah the screen was opened for, then Browse All.
    static func title(
        initialTitle: String,
        rewayatName: String?,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        guard initialTitle == defaultTitle else { return initialTitle }
        if let rewayatName, !rewayatName.isEmpty {
            let entry = engine.resolveRewayatInput(rawOrSlug: rewayatName)
            return M5Formatting.localizedRewayahName(
                slug: entry?.slug ?? rewayatName,
                fallback: entry?.displayName ?? rewayatName,
                engine: engine,
                language: language
            )
        }
        return BayaanLocalizedText.t(
            engine,
            "home:browse.browseAll",
            language: language,
            en: defaultTitle,
            ar: "تصفّح الكل"
        )
    }

    static func recitersFound(
        _ count: Int,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        BayaanLocalizedText.tPlural(
            engine,
            "home:browse.recitersFound",
            count: Int64(count),
            language: language,
            en: "\(count) reciters found with current filters",
            ar: "\(count) قارئ مطابق للفلاتر الحالية"
        )
    }
}
