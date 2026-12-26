import SwiftUI

#if os(iOS)
import UIKit
#endif

/// Size and safe area of the window that hosts a page. With two iPad windows on screen they differ, so they
/// cannot be taken from whichever scene `connectedScenes` lists first.
struct MushafWindowGeometry: Equatable {
    var size: CGSize
    var safeTop: CGFloat = 0
    var safeBottom: CGFloat = 0
    var safeLeft: CGFloat = 0
    var safeRight: CGFloat = 0
    #if os(iOS)
    /// The window the numbers came from.
    weak var window: UIWindow?
    #endif
}

#if os(iOS)
extension MushafWindowGeometry {
    /// Nil while the window has no size.
    @MainActor
    init?(reading window: UIWindow) {
        guard window.bounds.width > 0, window.bounds.height > 0 else { return nil }
        let insets = window.safeAreaInsets
        self.init(
            size: window.bounds.size,
            safeTop: insets.top,
            safeBottom: insets.bottom,
            safeLeft: insets.left,
            safeRight: insets.right,
            window: window
        )
    }

    /// The same window as it is now. A page lays out in a rotation before the change is reported, so it
    /// cannot use the reported numbers.
    @MainActor
    var current: MushafWindowGeometry {
        window.flatMap { MushafWindowGeometry(reading: $0) } ?? self
    }
}
#endif

extension View {
    /// Reports the hosting window of this view, and every change of its size or safe area.
    @ViewBuilder
    func onHostWindowGeometry(_ onChange: @escaping @MainActor (MushafWindowGeometry) -> Void) -> some View {
        #if os(iOS)
        background(MushafHostWindowReader(onChange: onChange))
        #else
        self
        #endif
    }
}

#if os(iOS)
private struct MushafHostWindowReader: UIViewRepresentable {
    let onChange: @MainActor (MushafWindowGeometry) -> Void

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.onChange = onChange
        return view
    }

    func updateUIView(_ uiView: ReaderView, context: Context) {
        uiView.onChange = onChange
        uiView.report()
    }

    final class ReaderView: UIView {
        var onChange: (@MainActor (MushafWindowGeometry) -> Void)?
        private var reported: MushafWindowGeometry?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            report()
        }

        func report() {
            // These callbacks run inside a view update, where SwiftUI state must not change. Asking the
            // window for its safe area there can also make UIKit lay it out, back into that update.
            Task { @MainActor [weak self] in
                guard let self, let window = self.window,
                      let geometry = MushafWindowGeometry(reading: window), geometry != self.reported
                else { return }
                self.reported = geometry
                self.onChange?(geometry)
            }
        }
    }
}
#endif
