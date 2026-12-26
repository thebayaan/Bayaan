#if os(iOS)
import UIKit
#endif

// A page changes by a turn (the audio follow, the recitation, the keyboard), which the pager slides to
// (`navigateToPageAnimated`, `components/mushaf/main.tsx`), or by a jump or a swipe, which it does not.

extension MushafReaderStore {
    func turnToPage(_ page: UInt16) {
        let previous = currentPage
        onPageSettled(page)
        if currentPage != previous { isPageTurnPending = true }
    }

    /// True once after a turn. A pager asks when it moves to the reader's page.
    func takePageTurn() -> Bool {
        defer { isPageTurnPending = false }
        return isPageTurnPending
    }
}

enum MushafPageTurn {
    /// Only a turn to the neighbouring page or spread slides: pages further off are not loaded.
    static func slides(isTurn: Bool, from: Int, to: Int, isOnScreen: Bool, reduceMotion: Bool) -> Bool {
        isTurn && isOnScreen && !reduceMotion && abs(to - from) == 1
    }
}

#if os(iOS)
/// A pager's slide in progress. The pager's page is already the one slid to, so its delegate reports
/// nothing that the scroll passes, and `land` puts it there without animation.
@MainActor
final class MushafPageSlide {
    private(set) var isRunning = false
    private var fallback: Task<Void, Never>?

    /// Also replaces a slide still running.
    func start(_ scrollView: UIScrollView, to offset: CGPoint, land: @escaping @MainActor () -> Void) {
        fallback?.cancel()
        isRunning = true
        scrollView.setContentOffset(offset, animated: true)
        // A touch that stops the scroll without dragging it may report no end.
        fallback = Task { [weak scrollView] in
            repeat {
                try? await Task.sleep(nanoseconds: 600_000_000)
                guard !Task.isCancelled else { return }
            } while scrollView?.isTracking == true
            land()
        }
    }

    /// The slide has landed, the user has taken the page, or a jump or a new layout replaces it.
    func stop() {
        fallback?.cancel()
        fallback = nil
        isRunning = false
    }
}
#endif
