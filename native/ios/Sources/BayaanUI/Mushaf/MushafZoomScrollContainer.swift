import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

private let mushafMinZoom: CGFloat = 1.0
private let mushafMaxZoom: CGFloat = 2.5
private let mushafDoubleTapZoom: CGFloat = 1.75
private let mushafZoomActiveThreshold: CGFloat = 1.02

#if os(iOS)
// MARK: - Native UIKit Vector Pinch-Zoom Container (`1.0x` -> `2.5x`, Crisp Retina Re-Rasterization)

/// Specialized `UIScrollView` subclass backing `MushafZoomScrollContainer`.
///
/// Strictly clamps minimum zoom at `1.0` (never shrinks smaller than the default Mushaf page,
/// `bouncesZoom = false`), keeps `panGestureRecognizer` disabled at `1.0x` so horizontal page
/// swipes go straight to the enclosing Mushaf pager with zero friction, and synchronizes crisp
/// vector `contentScaleFactor` / `layer.contentsScale` onto CoreGraphics leaf canvases.
internal final class MushafZoomUIScrollView: UIScrollView {
    var appliedVectorScale: CGFloat = 0

    func resolvedBaseScale() -> CGFloat {
        let traitScale = traitCollection.displayScale
        if traitScale > 0 { return traitScale }
        if let windowScale = window?.screen.scale, windowScale > 0 {
            return windowScale
        }
        return 2.0
    }

    func targetVectorScale(for zoom: CGFloat) -> CGFloat {
        let base = resolvedBaseScale()
        let clampedZoom = min(max(zoom, mushafMinZoom), mushafMaxZoom)
        let isPad = traitCollection.userInterfaceIdiom == .pad
            || UIDevice.current.userInterfaceIdiom == .pad
        let maxSafeVectorScale: CGFloat = isPad ? 4.5 : 6.0
        return min(base * clampedZoom, maxSafeVectorScale)
    }

    func syncVectorScaleIfNeeded(for canvasView: UIView) {
        let target = targetVectorScale(for: zoomScale)
        if abs(canvasView.contentScaleFactor - target) > 0.01
            || abs(canvasView.layer.contentsScale - target) > 0.01
        {
            canvasView.contentScaleFactor = target
            canvasView.layer.contentsScale = target
            canvasView.setNeedsDisplay()
        }
    }
}

/// Native iOS `UIScrollView` vector zoom container for single-page Classic Mushaf:
/// - Zooms strictly `1.0x` -> `2.5x` around the user's exact pinch focal point (`bouncesZoom = false`,
///   hard-clamped so the page NEVER shrinks below `1.0x`).
/// - Re-rasterizes `DKMushafCanvasUIView` and `QCFCanvasUIView` at `min(baseScale * scale, isPad ? 4.5 : 6.0)`
///   after pinch zoom and double-tap zoom so Arabic calligraphy, tajweed, and QCF V4 glyphs stay razor-sharp
///   while preserving Jetsam memory headroom on 4 GB RAM iPhones and large iPads.
/// - Disables inner panning at `<= 1.02x` so horizontal page swipes pass straight to the Mushaf pager.
/// - Double-tap smoothly toggles `1.0x <-> 1.75x` centered on the tap point.
/// - Resets cleanly to `1.0x` whenever `pageNumber` changes or `isActivePage` becomes `false`.
internal struct MushafZoomHostedContent<Hosted: View>: View {
    let content: Hosted
    let language: LanguageCode
    let colorScheme: ColorScheme

    var body: some View {
        content
            .environment(\.bayaanLanguage, language)
            .environment(\.colorScheme, colorScheme)
    }
}

public struct MushafZoomScrollContainer<Content: View>: UIViewRepresentable {
    public let pageNumber: UInt16
    public let isActivePage: Bool
    public let viewportSize: CGSize
    public let isZoomEnabled: Bool
    public let onZoomedChanged: ((Bool) -> Void)?
    public let content: Content

    public init(
        pageNumber: UInt16,
        isActivePage: Bool = true,
        viewportSize: CGSize,
        isZoomEnabled: Bool = true,
        onZoomedChanged: ((Bool) -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.pageNumber = pageNumber
        self.isActivePage = isActivePage
        self.viewportSize = viewportSize
        self.isZoomEnabled = isZoomEnabled
        self.onZoomedChanged = onZoomedChanged
        self.content = content()
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(
            content: content,
            pageNumber: pageNumber,
            isActivePage: isActivePage,
            viewportSize: viewportSize,
            isZoomEnabled: isZoomEnabled,
            onZoomedChanged: onZoomedChanged
        )
    }

    public func makeUIView(context: Context) -> UIScrollView {
        let scrollView = MushafZoomUIScrollView(frame: CGRect(origin: .zero, size: viewportSize))
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = mushafMinZoom
        scrollView.maximumZoomScale = isZoomEnabled ? mushafMaxZoom : mushafMinZoom
        scrollView.zoomScale = mushafMinZoom
        scrollView.bouncesZoom = false
        scrollView.bounces = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.alwaysBounceVertical = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.insetsLayoutMarginsFromSafeArea = false
        scrollView.decelerationRate = .normal
        scrollView.backgroundColor = .clear
        scrollView.isOpaque = false
        scrollView.clipsToBounds = true
        // Keep `isScrollEnabled = true` so `pinchGestureRecognizer` stays active, while disabling
        // `panGestureRecognizer` at `1.0x` so horizontal page swipes pass straight to the outer pager.
        scrollView.isScrollEnabled = true
        scrollView.panGestureRecognizer.isEnabled = false
        scrollView.pinchGestureRecognizer?.isEnabled = isZoomEnabled

        let zoomContent = context.coordinator.zoomContentView
        context.coordinator.hostingController.rootView = MushafZoomHostedContent(
            content: content,
            language: context.environment.bayaanLanguage,
            colorScheme: context.environment.colorScheme
        )
        let safeSize = Self.sanitizedSize(viewportSize)
        zoomContent.frame = CGRect(origin: .zero, size: safeSize)
        scrollView.contentSize = safeSize
        scrollView.addSubview(zoomContent)

        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false
        doubleTap.delegate = context.coordinator
        doubleTap.isEnabled = isZoomEnabled
        scrollView.addGestureRecognizer(doubleTap)

        context.coordinator.scrollView = scrollView
        context.coordinator.doubleTapRecognizer = doubleTap
        return scrollView
    }

    public func updateUIView(_ uiView: UIScrollView, context: Context) {
        guard let scrollView = uiView as? MushafZoomUIScrollView else { return }
        let coordinator = context.coordinator
        coordinator.onZoomedChanged = onZoomedChanged
        coordinator.isZoomEnabled = isZoomEnabled
        coordinator.hostingController.rootView = MushafZoomHostedContent(
            content: content,
            language: context.environment.bayaanLanguage,
            colorScheme: context.environment.colorScheme
        )

        let targetMaxZoom = isZoomEnabled ? mushafMaxZoom : mushafMinZoom
        if abs(scrollView.maximumZoomScale - targetMaxZoom) > 0.001 {
            scrollView.maximumZoomScale = targetMaxZoom
        }
        scrollView.pinchGestureRecognizer?.isEnabled = isZoomEnabled
        coordinator.doubleTapRecognizer?.isEnabled = isZoomEnabled

        let safeSize = Self.sanitizedSize(viewportSize)
        let sizeChanged = abs(safeSize.width - coordinator.lastViewportSize.width) > 0.5
            || abs(safeSize.height - coordinator.lastViewportSize.height) > 0.5
        let pageChanged = coordinator.lastPageNumber != pageNumber
        let deactivated = coordinator.lastIsActivePage && !isActivePage

        coordinator.lastPageNumber = pageNumber
        coordinator.lastIsActivePage = isActivePage

        if pageChanged || deactivated || !isZoomEnabled || sizeChanged {
            coordinator.resetZoomImmediately(in: scrollView, deferCallback: true)
        }

        if sizeChanged {
            coordinator.lastViewportSize = safeSize
            coordinator.zoomContentView.transform = .identity
            coordinator.zoomContentView.frame = CGRect(origin: .zero, size: safeSize)
            coordinator.hostingController.view.frame = coordinator.zoomContentView.bounds
            scrollView.contentSize = safeSize
        } else if scrollView.zoomScale > mushafZoomActiveThreshold {
            // Ensure any asynchronously mounted leaf canvas (e.g. QCF page finishing load)
            // receives the active zoomed vector scale without altering zoom transform.
            coordinator.syncCurrentVectorScaleIfZoomed(in: scrollView)
        }
    }

    public static func dismantleUIView(_ uiView: UIScrollView, coordinator: Coordinator) {
        uiView.delegate = nil
        if let doubleTap = coordinator.doubleTapRecognizer {
            doubleTap.delegate = nil
            uiView.removeGestureRecognizer(doubleTap)
        }
        coordinator.doubleTapRecognizer = nil
        coordinator.hostingController.willMove(toParent: nil)
        coordinator.hostingController.view.removeFromSuperview()
        coordinator.hostingController.removeFromParent()
        coordinator.zoomContentView.removeFromSuperview()
        coordinator.reportUnzoomedBeforeDismantle()
        coordinator.onZoomedChanged = nil
        coordinator.scrollView = nil
    }

    private static func sanitizedSize(_ size: CGSize) -> CGSize {
        CGSize(width: max(1, size.width), height: max(1, size.height))
    }

    @MainActor
    public final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        let zoomContentView: UIView
        let hostingController: UIHostingController<MushafZoomHostedContent<Content>>
        weak var scrollView: MushafZoomUIScrollView?
        weak var doubleTapRecognizer: UITapGestureRecognizer?
        var lastPageNumber: UInt16
        var lastIsActivePage: Bool
        var lastViewportSize: CGSize
        var isZoomEnabled: Bool
        var onZoomedChanged: ((Bool) -> Void)?

        private var isReportedZoomed: Bool = false
        private var isClampingZoom: Bool = false
        private var isClampingOffset: Bool = false

        init(
            content: Content,
            pageNumber: UInt16,
            isActivePage: Bool,
            viewportSize: CGSize,
            isZoomEnabled: Bool,
            onZoomedChanged: ((Bool) -> Void)?
        ) {
            let safeSize = MushafZoomScrollContainer.sanitizedSize(viewportSize)
            let container = UIView(frame: CGRect(origin: .zero, size: safeSize))
            container.backgroundColor = .clear
            container.isOpaque = false
            container.insetsLayoutMarginsFromSafeArea = false

            let host = UIHostingController(
                rootView: MushafZoomHostedContent(
                    content: content,
                    language: .en,
                    colorScheme: .light
                )
            )
            if #available(iOS 16.4, *) {
                host.safeAreaRegions = []
            }
            host.view.backgroundColor = .clear
            host.view.isOpaque = false
            host.view.insetsLayoutMarginsFromSafeArea = false
            host.view.frame = container.bounds
            host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.addSubview(host.view)

            self.zoomContentView = container
            self.hostingController = host
            self.lastPageNumber = pageNumber
            self.lastIsActivePage = isActivePage
            self.lastViewportSize = safeSize
            self.isZoomEnabled = isZoomEnabled
            self.onZoomedChanged = onZoomedChanged
            super.init()
        }

        // MARK: - UIScrollViewDelegate

        public func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            isZoomEnabled ? zoomContentView : nil
        }

        public func scrollViewDidZoom(_ scrollView: UIScrollView) {
            guard !isClampingZoom else { return }
            if scrollView.zoomScale < mushafMinZoom {
                isClampingZoom = true
                scrollView.zoomScale = mushafMinZoom
                scrollView.contentOffset = .zero
                isClampingZoom = false
            } else if scrollView.zoomScale > mushafMaxZoom {
                isClampingZoom = true
                scrollView.zoomScale = mushafMaxZoom
                isClampingZoom = false
            }

            if zoomContentView.frame.origin != .zero {
                zoomContentView.frame.origin = .zero
            }

            let isZoomed = scrollView.zoomScale > mushafZoomActiveThreshold
            if scrollView.panGestureRecognizer.isEnabled != isZoomed {
                scrollView.panGestureRecognizer.isEnabled = isZoomed
            }
            if !isZoomed && scrollView.contentOffset != .zero {
                isClampingOffset = true
                scrollView.contentOffset = .zero
                isClampingOffset = false
            }
            reportZoomStateIfChanged(isZoomed)
        }

        public func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard !isClampingOffset else { return }
            let maxX = max(0, scrollView.contentSize.width - scrollView.bounds.width)
            let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height)
            let clampedX: CGFloat
            let clampedY: CGFloat
            if scrollView.zoomScale <= mushafZoomActiveThreshold {
                clampedX = 0
                clampedY = 0
            } else {
                clampedX = min(max(0, scrollView.contentOffset.x), maxX)
                clampedY = min(max(0, scrollView.contentOffset.y), maxY)
            }
            if abs(scrollView.contentOffset.x - clampedX) > 0.25
                || abs(scrollView.contentOffset.y - clampedY) > 0.25
            {
                isClampingOffset = true
                scrollView.contentOffset = CGPoint(x: clampedX, y: clampedY)
                isClampingOffset = false
            }
        }

        public func scrollViewDidEndZooming(
            _ scrollView: UIScrollView,
            with view: UIView?,
            atScale scale: CGFloat
        ) {
            guard let zoomScroll = scrollView as? MushafZoomUIScrollView else { return }
            if scale <= mushafZoomActiveThreshold {
                if abs(scrollView.zoomScale - mushafMinZoom) > 0.001 {
                    UIView.animate(
                        withDuration: 0.16,
                        delay: 0,
                        options: [.curveEaseOut, .beginFromCurrentState]
                    ) {
                        scrollView.setZoomScale(mushafMinZoom, animated: false)
                        scrollView.contentOffset = .zero
                    } completion: { [weak self, weak zoomScroll] _ in
                        guard let self, let zoomScroll else { return }
                        self.finalizeZoomScale(mushafMinZoom, in: zoomScroll)
                    }
                } else {
                    scrollView.zoomScale = mushafMinZoom
                    scrollView.contentOffset = .zero
                    finalizeZoomScale(mushafMinZoom, in: zoomScroll)
                }
            } else {
                let clamped = min(scale, mushafMaxZoom)
                if scrollView.zoomScale > mushafMaxZoom {
                    scrollView.zoomScale = clamped
                }
                finalizeZoomScale(clamped, in: zoomScroll)
            }
        }

        // MARK: - Double-Tap Zoom (`1.0x <-> 1.75x`)

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended,
                  isZoomEnabled,
                  let scrollView
            else { return }

            if scrollView.zoomScale > mushafZoomActiveThreshold {
                UIView.animate(
                    withDuration: 0.25,
                    delay: 0,
                    options: [.curveEaseInOut, .beginFromCurrentState]
                ) {
                    scrollView.setZoomScale(mushafMinZoom, animated: false)
                    scrollView.contentOffset = .zero
                } completion: { [weak self, weak scrollView] _ in
                    guard let self, let scrollView else { return }
                    self.finalizeZoomScale(mushafMinZoom, in: scrollView)
                }
            } else {
                let tapPoint = recognizer.location(in: zoomContentView)
                let targetRect = Self.zoomRect(
                    for: mushafDoubleTapZoom,
                    center: tapPoint,
                    in: scrollView
                )
                UIView.animate(
                    withDuration: 0.25,
                    delay: 0,
                    options: [.curveEaseInOut, .beginFromCurrentState]
                ) {
                    scrollView.zoom(to: targetRect, animated: false)
                } completion: { [weak self, weak scrollView] _ in
                    guard let self, let scrollView else { return }
                    self.finalizeZoomScale(scrollView.zoomScale, in: scrollView)
                }
            }
        }

        public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            // Avoid double-tap zooming interactive buttons (e.g. QCF offline Retry button).
            var cursor = touch.view
            while let view = cursor {
                if view is UIControl { return false }
                if view === scrollView { break }
                cursor = view.superview
            }
            return isZoomEnabled
        }

        // MARK: - Vector Scale & Reset Helpers

        func finalizeZoomScale(_ scale: CGFloat, in scrollView: MushafZoomUIScrollView) {
            let effectiveScale = scale <= mushafZoomActiveThreshold
                ? mushafMinZoom
                : min(scale, mushafMaxZoom)
            let isZoomed = effectiveScale > mushafZoomActiveThreshold

            if !isZoomed {
                if abs(scrollView.zoomScale - mushafMinZoom) > 0.001 {
                    isClampingZoom = true
                    scrollView.zoomScale = mushafMinZoom
                    isClampingZoom = false
                }
                if scrollView.contentOffset != .zero {
                    isClampingOffset = true
                    scrollView.contentOffset = .zero
                    isClampingOffset = false
                }
            }

            scrollView.panGestureRecognizer.isEnabled = isZoomed
            let targetVectorScale = scrollView.targetVectorScale(for: effectiveScale)
            scrollView.appliedVectorScale = targetVectorScale
            applyVectorScaleRecursively(in: zoomContentView, targetScale: targetVectorScale)
            reportZoomStateIfChanged(isZoomed)
        }

        func syncCurrentVectorScaleIfZoomed(in scrollView: MushafZoomUIScrollView) {
            guard scrollView.zoomScale > mushafZoomActiveThreshold else { return }
            let targetVectorScale = scrollView.targetVectorScale(for: scrollView.zoomScale)
            applyVectorScaleRecursively(in: zoomContentView, targetScale: targetVectorScale)
        }

        func resetZoomImmediately(in scrollView: MushafZoomUIScrollView, deferCallback: Bool = false) {
            isClampingZoom = true
            isClampingOffset = true
            if abs(scrollView.zoomScale - mushafMinZoom) > 0.001 {
                scrollView.setZoomScale(mushafMinZoom, animated: false)
            }
            if scrollView.contentOffset != .zero {
                scrollView.setContentOffset(.zero, animated: false)
            }
            zoomContentView.frame.origin = .zero
            scrollView.panGestureRecognizer.isEnabled = false
            isClampingOffset = false
            isClampingZoom = false

            let baseScale = scrollView.targetVectorScale(for: mushafMinZoom)
            scrollView.appliedVectorScale = baseScale
            applyVectorScaleRecursively(in: zoomContentView, targetScale: baseScale)
            reportZoomStateIfChanged(false, deferCallback: deferCallback)
        }

        /// The container goes away while zoomed, as in a rotation to landscape, so the reader must hear that
        /// the zoom ended. The report waits for the view update to finish.
        func reportUnzoomedBeforeDismantle() {
            guard isReportedZoomed else { return }
            isReportedZoomed = false
            let report = onZoomedChanged
            Task { @MainActor in
                report?(false)
            }
        }

        private func applyVectorScaleRecursively(in view: UIView, targetScale: CGFloat) {
            if view is DKMushafCanvasUIView || view is QCFCanvasUIView {
                if abs(view.contentScaleFactor - targetScale) > 0.01
                    || abs(view.layer.contentsScale - targetScale) > 0.01
                {
                    view.contentScaleFactor = targetScale
                    view.layer.contentsScale = targetScale
                    view.setNeedsDisplay()
                }
                return
            }
            for subview in view.subviews {
                applyVectorScaleRecursively(in: subview, targetScale: targetScale)
            }
        }

        private func reportZoomStateIfChanged(_ isZoomed: Bool, deferCallback: Bool = false) {
            guard isReportedZoomed != isZoomed else { return }
            isReportedZoomed = isZoomed
            if deferCallback {
                Task { @MainActor [weak self] in
                    guard let self, self.isReportedZoomed == isZoomed else { return }
                    self.onZoomedChanged?(isZoomed)
                }
            } else {
                onZoomedChanged?(isZoomed)
            }
        }

        static func zoomRect(
            for scale: CGFloat,
            center: CGPoint,
            in scrollView: UIScrollView
        ) -> CGRect {
            let clampedScale = min(max(scale, mushafMinZoom), mushafMaxZoom)
            let width = scrollView.bounds.width / clampedScale
            let height = scrollView.bounds.height / clampedScale
            let rawX = center.x - width * 0.5
            let rawY = center.y - height * 0.5
            let maxX = max(0, scrollView.bounds.width - width)
            let maxY = max(0, scrollView.bounds.height - height)
            return CGRect(
                x: min(max(0, rawX), maxX),
                y: min(max(0, rawY), maxY),
                width: width,
                height: height
            )
        }
    }
}
#endif
