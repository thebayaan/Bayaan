import Observation
import SwiftUI

/// The safe area of the app's window, for views that cannot read it from their own geometry.
///
/// A view's `body` must not ask the window itself: UIKit can answer by laying the window out, which
/// calls back into the SwiftUI update that is asking. `reportsWindowInsets()` measures it in between.
@MainActor
@Observable
final class BayaanWindowInsets {
    static let shared = BayaanWindowInsets()

    private(set) var top: CGFloat = 0
    private(set) var bottom: CGFloat = 0

    init() {}

    func update(top: CGFloat, bottom: CGFloat) {
        if self.top != top { self.top = top }
        if self.bottom != bottom { self.bottom = bottom }
    }
}

extension View {
    /// Keeps `BayaanWindowInsets` up to date. The root needs it, and so does each full-screen cover:
    /// UIKit takes the root out of the window while one is open.
    func reportsWindowInsets() -> some View {
        onHostWindowGeometry { geometry in
            BayaanWindowInsets.shared.update(top: geometry.safeTop, bottom: geometry.safeBottom)
        }
    }
}
