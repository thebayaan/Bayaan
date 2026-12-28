import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Tab Selection (tab bar taps, sideways swipes and search)

enum ReciterTabs {
    /// Left free on both sides for the system back swipe, which starts on the right in Arabic.
    static let edgeWidth: CGFloat = 24
    static let minimumDrag: CGFloat = 24
    private static let pageDistance: CGFloat = 50
    private static let flickDistance: CGFloat = 150

    static func isSideways(_ translation: CGSize) -> Bool {
        abs(translation.width) > 1.5 * abs(translation.height)
    }

    /// The tab a finished swipe leads to, or nil when it doesn't change the tab. `startX` and `pageX` are
    /// global. A swipe to the left is always the next tab, because the tab bar runs left to right in Arabic too.
    static func swipeTarget(
        from index: Int,
        rewayatCount: Int,
        startX: CGFloat,
        translation: CGSize,
        predictedTranslation: CGSize,
        pageX: ClosedRange<CGFloat>
    ) -> Int? {
        guard isSideways(translation),
              startX > pageX.lowerBound + edgeWidth,
              startX < pageX.upperBound - edgeWidth
        else { return nil }
        let isFlick = abs(predictedTranslation.width) > flickDistance
            && (predictedTranslation.width < 0) == (translation.width < 0)
        guard abs(translation.width) > pageDistance || isFlick else { return nil }
        let target = index + (translation.width < 0 ? 1 : -1)
        return (0 ... rewayatCount).contains(target) ? target : nil
    }

    /// Tab of the page that lies under the search. It follows a tab chosen in the search, but not the move
    /// away from My Uploads that the search makes by itself.
    static func tabUnderSearch(selected: Int, returnsToUploads: Bool) -> Int {
        returnsToUploads ? 0 : selected
    }

    /// Search covers the surahs of a rewayah, so it leaves My Uploads for the rewayah shown last.
    static func searchTab(selected: Int, lastRewayat: Int, rewayatCount: Int) -> Int {
        guard selected == 0, rewayatCount > 0 else { return selected }
        return max(1, min(lastRewayat, rewayatCount))
    }
}

/// Tells a tap from a swipe that ends on the row it started on, which SwiftUI also reports as a tap.
final class ReciterSwipeTapGuard {
    private static let settleTime: TimeInterval = 0.2
    private var isSwiping = false
    private var endedAt: TimeInterval = -.infinity

    func setSwiping(_ swiping: Bool, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        if isSwiping, !swiping { endedAt = now }
        isSwiping = swiping
    }

    func allowsTap(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        !isSwiping && now - endedAt > Self.settleTime
    }
}

/// Moves between My Uploads and the rewayat on a sideways swipe, next to the page's vertical scrolling.
struct ReciterTabSwipeModifier: ViewModifier {
    let page: GeometryProxy
    let selectedIndex: Int
    let rewayatCount: Int
    let tapGuard: ReciterSwipeTapGuard
    let onSelect: (Int) -> Void

    @Environment(\.layoutDirection) private var layoutDirection
    @GestureState private var isSwiping = false

    func body(content: Content) -> some View {
        content
            .environment(\.layoutDirection, layoutDirection)
            // A slow swipe over a card must not also count as a long press on it.
            .environment(\.bayaanFingerIsSwiping, isSwiping)
            .contentShape(Rectangle())
            .simultaneousGesture(swipe)
            // Gesture x must grow to the right in Arabic too; the content keeps the app's direction.
            .environment(\.layoutDirection, .leftToRight)
            // Also runs when the system cancels the gesture, which never reaches `onEnded`.
            .onChange(of: isSwiping) { _, swiping in
                tapGuard.setSwiping(swiping)
            }
    }

    /// Two readings of one drag. The view's own x says which way the finger went, and the screen's y is
    /// not moved along by the page scrolling under it.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: ReciterTabs.minimumDrag, coordinateSpace: .local)
            .simultaneously(with: DragGesture(minimumDistance: ReciterTabs.minimumDrag, coordinateSpace: .global))
            .updating($isSwiping) { value, state, _ in
                if let screen = value.second, ReciterTabs.isSideways(screen.translation) { state = true }
            }
            .onEnded { value in
                guard let local = value.first, let screen = value.second else { return }
                finishSwipe(local: local, screen: screen)
            }
    }

    private func finishSwipe(local: DragGesture.Value, screen: DragGesture.Value) {
        let frame = page.frame(in: .global)
        let target = ReciterTabs.swipeTarget(
            from: selectedIndex,
            rewayatCount: rewayatCount,
            startX: screen.startLocation.x,
            translation: CGSize(width: local.translation.width, height: screen.translation.height),
            predictedTranslation: CGSize(
                width: local.predictedEndTranslation.width,
                height: screen.predictedEndTranslation.height
            ),
            pageX: frame.minX ... frame.maxX
        )
        if let target { onSelect(target) }
    }
}

// MARK: - Navigation Bar

/// Names the reciter in the bar once the hero has gone, and makes the bar opaque so that the rows
/// don't show through above the pinned header.
struct ReciterNavigationBarModifier: ViewModifier {
    let title: String
    let isOpaque: Bool
    let background: Color

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .background(ReciterContentPopBlocker().allowsHitTesting(false))
            .navigationTitle(isOpaque ? title : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbarBackground(background, for: .navigationBar)
            .toolbarBackground(isOpaque ? .visible : .hidden, for: .navigationBar)
        #else
        content
        #endif
    }
}

#if os(iOS)
/// From iOS 26 a swipe to the right anywhere on a page goes back, which is also the swipe to the
/// previous tab. While this page is on top only the swipe from the edge goes back.
private struct ReciterContentPopBlocker: UIViewControllerRepresentable {
    final class Controller: UIViewController {
        private weak var blocked: UIGestureRecognizer?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            #if compiler(>=6.2)
            if #available(iOS 26.0, *),
               let recognizer = navigationController?.interactiveContentPopGestureRecognizer,
               recognizer.isEnabled
            {
                recognizer.isEnabled = false
                blocked = recognizer
            }
            #endif
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            blocked?.isEnabled = true
            blocked = nil
        }
    }

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.view.backgroundColor = .clear
        controller.view.isUserInteractionEnabled = false
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {}
}
#endif
