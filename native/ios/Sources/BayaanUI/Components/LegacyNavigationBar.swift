import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The back button RN draws below iOS 26: its own arrow in most stacks (`Header.tsx`,
/// `NavigationButtons`), the system's chevron in Adhkar and Settings.
enum LegacyBackIcon {
    case arrow
    case chevron
}

extension View {
    /// Below iOS 26, gives a pushed page RN's navigation bar: only the icon to go back, without the
    /// name of the last page, in the text colour, over the page's background. Does nothing on iOS 26.
    @ViewBuilder
    func legacyNavigationBar(back icon: LegacyBackIcon = .arrow) -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            self
        } else {
            modifier(LegacyNavigationBarModifier(icon: icon))
        }
        #else
        self
        #endif
    }
}

#if os(iOS)
private struct LegacyNavigationBarModifier: ViewModifier {
    @Environment(\.bayaanTheme) private var theme
    let icon: LegacyBackIcon

    func body(content: Content) -> some View {
        content.background(
            LegacyNavigationBarStyler(icon: icon, tint: theme.text, background: theme.background)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        )
    }
}

/// SwiftUI has no way to drop the back button's title or change its icon and keep the swipe back.
private struct LegacyNavigationBarStyler: UIViewControllerRepresentable {
    let icon: LegacyBackIcon
    let tint: Color
    let background: Color

    func makeUIViewController(context: Context) -> LegacyNavigationBarController {
        LegacyNavigationBarController()
    }

    func updateUIViewController(_ controller: LegacyNavigationBarController, context: Context) {
        controller.icon = icon
        controller.tint = UIColor(tint)
        controller.barBackground = UIColor(background)
        controller.styleIfOnTop()
    }
}

final class LegacyNavigationBarController: UIViewController {
    var icon = LegacyBackIcon.arrow
    var tint = UIColor.label
    var barBackground = UIColor.systemBackground

    override func loadView() {
        view = UIView()
        view.isHidden = true
        view.isUserInteractionEnabled = false
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        styleIfOnTop()
    }

    /// Also puts the bar right after a swipe back that was let go.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        styleIfOnTop()
    }

    /// A covered page must not restyle the bar of the page above it.
    func styleIfOnTop() {
        guard let stack = navigationController, let top = stack.topViewController, isInside(top) else { return }
        // The title in a back button belongs to the page below.
        for page in stack.viewControllers where page.navigationItem.backButtonDisplayMode != .minimal {
            page.navigationItem.backButtonDisplayMode = .minimal
        }
        let bar = stack.navigationBar
        bar.tintColor = tint

        let scrolled = UINavigationBarAppearance()
        scrolled.configureWithOpaqueBackground()
        scrolled.backgroundColor = barBackground
        scrolled.shadowColor = .clear
        let atTop = UINavigationBarAppearance()
        atTop.configureWithTransparentBackground()
        for appearance in [scrolled, atTop] {
            appearance.titleTextAttributes[.foregroundColor] = tint
            setIcon(on: appearance)
        }
        bar.standardAppearance = scrolled
        bar.compactAppearance = scrolled
        bar.scrollEdgeAppearance = atTop
        // A page that hides its bar's background has appearances of its own.
        let item = top.navigationItem
        for own in [item.standardAppearance, item.compactAppearance, item.scrollEdgeAppearance] {
            if let own { setIcon(on: own) }
        }
    }

    private func setIcon(on appearance: UINavigationBarAppearance) {
        let image = icon == .arrow ? Self.arrow(in: tint) : nil
        appearance.setBackIndicatorImage(image, transitionMaskImage: image)
    }

    private func isInside(_ page: UIViewController) -> Bool {
        var controller: UIViewController? = self
        while let current = controller {
            if current === page { return true }
            controller = current.parent
        }
        return false
    }

    /// Feather's `arrow-left`, 24pt. The colour is part of the image: UIKit draws a template of our own in
    /// the system's blue, whatever the bar's tint.
    private static func arrow(in color: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).image { _ in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 19, y: 12))
            path.addLine(to: CGPoint(x: 5, y: 12))
            path.move(to: CGPoint(x: 12, y: 19))
            path.addLine(to: CGPoint(x: 5, y: 12))
            path.addLine(to: CGPoint(x: 12, y: 5))
            path.lineWidth = 2
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            color.setStroke()
            path.stroke()
        }
        .withRenderingMode(.alwaysOriginal)
        .withAlignmentRectInsets(UIEdgeInsets(top: 0, left: -8, bottom: 0, right: 0))
        .imageFlippedForRightToLeftLayoutDirection()
    }
}
#endif
