import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

/// Expands `FullPlayerView` to full window bounds when presented as a `.sheet` on iPad
/// so `TabletPlayerLayout` (`>= 768pt` / `>= 900pt`) receives the true iPad window size
/// instead of iPadOS's compact 580pt default form sheet.
struct BayaanFullPlayerSheetSizingModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *), UIDevice.current.userInterfaceIdiom == .pad {
            content.presentationSizing(BayaanFullPlayerSheetSizing())
        } else {
            content
        }
        #else
        if #available(macOS 15.0, *) {
            content.presentationSizing(BayaanFullPlayerSheetSizing())
        } else {
            content
        }
        #endif
    }
}

@available(iOS 18.0, macOS 15.0, *)
private struct BayaanFullPlayerSheetSizing: PresentationSizing {
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize.infinity
    }
}

/// Legacy compatibility wrapper preserving `FullPlayerSheetView(player:onJumpToVerse:)`.
public struct FullPlayerSheetView: View {
    public let player: BayaanAudioPlayer
    public let engine: any BayaanEngineProtocol
    public let startWithQueue: Bool
    public let onJumpToVerse: (VerseKey) -> Void

    public init(
        player: BayaanAudioPlayer,
        engine: any BayaanEngineProtocol,
        startWithQueue: Bool = false,
        onJumpToVerse: @escaping (VerseKey) -> Void
    ) {
        self.player = player
        self.engine = engine
        self.startWithQueue = startWithQueue
        self.onJumpToVerse = onJumpToVerse
    }

    public var body: some View {
        FullPlayerView(
            player: player,
            engine: engine,
            startWithQueue: startWithQueue,
            onJumpToVerse: onJumpToVerse
        )
    }
}
