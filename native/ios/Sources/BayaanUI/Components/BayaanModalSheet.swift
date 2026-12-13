import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Exact Sheet Vector Icons (`Icons.tsx`, Feather, MaterialCommunityIcons)

/// Crisp 24x24 vector glyphs matching `origin/develop` custom `Icons.tsx` SVGs,
/// `Feather` outlines, and `MaterialCommunityIcons` glyphs used across M2/M3 sheets.
public enum BayaanSheetVectorGlyph: Sendable {
    // Custom Bayaan `components/Icons.tsx` SVGs
    case pageQuill
    case stackedVolumes
    case groupedLines
    case breakdown
    case mirrorWaves
    case chainLinks

    // Exact Feather 24x24 outline icons (strokeWidth 2, round cap/join)
    case featherBookmark
    case featherMinusCircle
    case featherXCircle
    case featherBookOpen
    case featherLock
    case featherDownload
    case featherInfo
    case featherMic
    case featherPause
    case featherSave
    case featherChevronLeft
    case featherSettings

    // Exact MaterialCommunityIcons 24x24 filled glyphs
    case mciTranslate
    case mciFileTreeOutline

    /// Whether this vector glyph conveys horizontal directionality (back chevron, leading-bar
    /// grouped lines, leading-trunk hierarchy tree) and should mirror automatically in RTL layouts.
    public var flipsInRTL: Bool {
        switch self {
        case .featherChevronLeft, .groupedLines, .mciFileTreeOutline:
            return true
        case .pageQuill, .stackedVolumes, .breakdown, .mirrorWaves, .chainLinks,
             .featherBookmark, .featherMinusCircle, .featherXCircle, .featherBookOpen,
             .featherLock, .featherDownload, .featherInfo, .featherMic, .featherPause,
             .featherSave, .featherSettings, .mciTranslate:
            return false
        }
    }
}

public struct BayaanSheetVectorIcon: View {
    public let glyph: BayaanSheetVectorGlyph
    public let size: CGFloat
    public let color: Color

    public init(_ glyph: BayaanSheetVectorGlyph, size: CGFloat, color: Color) {
        self.glyph = glyph
        self.size = size
        self.color = color
    }

    public var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / 24.0
            let dx = (canvasSize.width - 24.0 * scale) * 0.5
            let dy = (canvasSize.height - 24.0 * scale) * 0.5
            context.translateBy(x: dx, y: dy)
            context.scaleBy(x: scale, y: scale)
            draw(glyph: glyph, in: &context)
        }
        .frame(width: size, height: size)
        .flipsForRightToLeftLayoutDirection(glyph.flipsInRTL)
        .accessibilityHidden(true)
    }

    private func draw(glyph: BayaanSheetVectorGlyph, in context: inout GraphicsContext) {
        switch glyph {
        case .pageQuill:
            // Icons.tsx:920-977
            strokeRect(CGRect(x: 3, y: 2, width: 14, height: 20), rx: 1.5, width: 1.3, opacity: 1.0, in: &context)
            strokeLine(from: CGPoint(x: 6, y: 6), to: CGPoint(x: 14, y: 6), width: 0.8, opacity: 0.4, in: &context)
            strokeLine(from: CGPoint(x: 6, y: 8.5), to: CGPoint(x: 14, y: 8.5), width: 0.8, opacity: 0.4, in: &context)
            strokeLine(from: CGPoint(x: 6, y: 11), to: CGPoint(x: 12, y: 11), width: 0.8, opacity: 0.4, in: &context)
            let quillBody = SVGPathParser.parseRaw("M21 2C21 2 18 5 16 9C15 11 14.5 13 14 15L15 15.5C16.5 13.5 18 11 19.5 8C21 5 22 3 21 2Z")
            context.fill(quillBody, with: .color(color.opacity(0.15)))
            context.stroke(quillBody, with: .color(color.opacity(0.15)), style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
            let quillTip = SVGPathParser.parseRaw("M14 15L13 19L15 15.5")
            context.stroke(quillTip, with: .color(color), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))

        case .stackedVolumes:
            // Icons.tsx:885-917
            strokeRect(CGRect(x: 2, y: 4, width: 13, height: 17), rx: 1.5, width: 1.2, opacity: 0.35, in: &context)
            strokeRect(CGRect(x: 5, y: 2.5, width: 13, height: 17), rx: 1.5, width: 1.2, opacity: 0.60, in: &context)
            strokeRect(CGRect(x: 8, y: 1, width: 13, height: 17), rx: 1.5, width: 1.3, opacity: 1.0, in: &context)

        case .groupedLines:
            // Icons.tsx:1868-1925
            fillRect(CGRect(x: 3, y: 2, width: 3, height: 8), rx: 1.5, opacity: 0.15, in: &context)
            strokeLine(from: CGPoint(x: 9, y: 4), to: CGPoint(x: 20, y: 4), width: 1.5, opacity: 1.0, in: &context)
            strokeLine(from: CGPoint(x: 9, y: 8), to: CGPoint(x: 17, y: 8), width: 1.5, opacity: 1.0, in: &context)
            fillRect(CGRect(x: 3, y: 14, width: 3, height: 8), rx: 1.5, opacity: 0.15, in: &context)
            strokeLine(from: CGPoint(x: 9, y: 16), to: CGPoint(x: 20, y: 16), width: 1.5, opacity: 1.0, in: &context)
            strokeLine(from: CGPoint(x: 9, y: 20), to: CGPoint(x: 15, y: 20), width: 1.5, opacity: 1.0, in: &context)

        case .breakdown:
            // Icons.tsx:1927-2038
            strokeRect(CGRect(x: 3, y: 2, width: 18, height: 6), rx: 2, width: 1.4, opacity: 1.0, in: &context)
            strokeLine(from: CGPoint(x: 7, y: 5), to: CGPoint(x: 17, y: 5), width: 1.5, opacity: 1.0, in: &context)
            strokeLine(from: CGPoint(x: 8, y: 8), to: CGPoint(x: 8, y: 11), width: 1.2, opacity: 0.4, cap: .butt, in: &context)
            strokeLine(from: CGPoint(x: 16, y: 8), to: CGPoint(x: 16, y: 11), width: 1.2, opacity: 0.4, cap: .butt, in: &context)
            strokeLine(from: CGPoint(x: 12, y: 8), to: CGPoint(x: 12, y: 11), width: 1.2, opacity: 0.4, cap: .butt, in: &context)
            for x in [2.0, 9.25, 16.5] {
                let r = CGRect(x: x, y: 11, width: 5.5, height: 5)
                fillRect(r, rx: 1.5, opacity: 0.10, in: &context)
                strokeRect(r, rx: 1.5, width: 1.2, opacity: 0.10, in: &context)
            }
            strokeLine(from: CGPoint(x: 3, y: 19), to: CGPoint(x: 6.5, y: 19), width: 1.1, opacity: 0.4, in: &context)
            strokeLine(from: CGPoint(x: 10.25, y: 19), to: CGPoint(x: 13.75, y: 19), width: 1.1, opacity: 0.4, in: &context)
            strokeLine(from: CGPoint(x: 17.5, y: 19), to: CGPoint(x: 21, y: 19), width: 1.1, opacity: 0.4, in: &context)

        case .mirrorWaves:
            // Icons.tsx:980-997
            let left = SVGPathParser.parseRaw("M10 4L4 8L10 12L4 16L10 20")
            let right = SVGPathParser.parseRaw("M14 4L20 8L14 12L20 16L14 20")
            let style = StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round)
            context.stroke(left, with: .color(color), style: style)
            context.stroke(right, with: .color(color), style: style)

        case .chainLinks:
            // Icons.tsx:1503-1525
            strokeLine(from: CGPoint(x: 9, y: 12), to: CGPoint(x: 15, y: 12), width: 1.5, opacity: 1.0, in: &context)
            strokeRect(CGRect(x: 3, y: 8, width: 8, height: 8), rx: 4, width: 1.5, opacity: 1.0, in: &context)
            strokeRect(CGRect(x: 13, y: 8, width: 8, height: 8), rx: 4, width: 1.5, opacity: 1.0, in: &context)

        case .featherBookmark:
            let p = SVGPathParser.parseRaw("M19 21l-7-5-7 5V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2z")
            context.stroke(p, with: .color(color), style: featherStroke)

        case .featherMinusCircle:
            let c = Path(ellipseIn: CGRect(x: 2, y: 2, width: 20, height: 20))
            context.stroke(c, with: .color(color), style: featherStroke)
            strokeLine(from: CGPoint(x: 8, y: 12), to: CGPoint(x: 16, y: 12), width: 2.0, opacity: 1.0, in: &context)

        case .featherXCircle:
            let c = Path(ellipseIn: CGRect(x: 2, y: 2, width: 20, height: 20))
            context.stroke(c, with: .color(color), style: featherStroke)
            strokeLine(from: CGPoint(x: 15, y: 9), to: CGPoint(x: 9, y: 15), width: 2.0, opacity: 1.0, in: &context)
            strokeLine(from: CGPoint(x: 9, y: 9), to: CGPoint(x: 15, y: 15), width: 2.0, opacity: 1.0, in: &context)

        case .featherBookOpen:
            let p1 = SVGPathParser.parseRaw("M2 3h6a4 4 0 0 1 4 4v14a3 3 0 0 0-3-3H2z")
            let p2 = SVGPathParser.parseRaw("M22 3h-6a4 4 0 0 0-4 4v14a3 3 0 0 1 3-3h7z")
            context.stroke(p1, with: .color(color), style: featherStroke)
            context.stroke(p2, with: .color(color), style: featherStroke)

        case .featherLock:
            strokeRect(CGRect(x: 3, y: 11, width: 18, height: 11), rx: 2, width: 2.0, opacity: 1.0, in: &context)
            let shackle = SVGPathParser.parseRaw("M7 11V7a5 5 0 0 1 10 0v4")
            context.stroke(shackle, with: .color(color), style: featherStroke)

        case .featherDownload:
            let tray = SVGPathParser.parseRaw("M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4")
            let chev = SVGPathParser.parseRaw("M7 10l5 5 5-5")
            context.stroke(tray, with: .color(color), style: featherStroke)
            context.stroke(chev, with: .color(color), style: featherStroke)
            strokeLine(from: CGPoint(x: 12, y: 15), to: CGPoint(x: 12, y: 3), width: 2.0, opacity: 1.0, in: &context)

        case .featherInfo:
            let c = Path(ellipseIn: CGRect(x: 2, y: 2, width: 20, height: 20))
            context.stroke(c, with: .color(color), style: featherStroke)
            strokeLine(from: CGPoint(x: 12, y: 16), to: CGPoint(x: 12, y: 12), width: 2.0, opacity: 1.0, in: &context)
            strokeLine(from: CGPoint(x: 12, y: 8), to: CGPoint(x: 12.01, y: 8), width: 2.0, opacity: 1.0, in: &context)

        case .featherMic:
            let capsule = SVGPathParser.parseRaw("M12 1a3 3 0 0 0-3 3v8a3 3 0 0 0 6 0V4a3 3 0 0 0-3-3z")
            let arc = SVGPathParser.parseRaw("M19 10v2a7 7 0 0 1-14 0v-2")
            context.stroke(capsule, with: .color(color), style: featherStroke)
            context.stroke(arc, with: .color(color), style: featherStroke)
            strokeLine(from: CGPoint(x: 12, y: 19), to: CGPoint(x: 12, y: 23), width: 2.0, opacity: 1.0, in: &context)
            strokeLine(from: CGPoint(x: 8, y: 23), to: CGPoint(x: 16, y: 23), width: 2.0, opacity: 1.0, in: &context)

        case .featherPause:
            strokeRect(CGRect(x: 6, y: 4, width: 4, height: 16), rx: 0.5, width: 2.0, opacity: 1.0, in: &context)
            strokeRect(CGRect(x: 14, y: 4, width: 4, height: 16), rx: 0.5, width: 2.0, opacity: 1.0, in: &context)

        case .featherSave:
            let outer = SVGPathParser.parseRaw("M19 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11l5 5v11a2 2 0 0 1-2 2z")
            let bottom = SVGPathParser.parseRaw("M17 21v-8H7v8")
            let top = SVGPathParser.parseRaw("M7 3v5h8")
            context.stroke(outer, with: .color(color), style: featherStroke)
            context.stroke(bottom, with: .color(color), style: featherStroke)
            context.stroke(top, with: .color(color), style: featherStroke)

        case .featherChevronLeft:
            let p = SVGPathParser.parseRaw("M15 18l-6-6 6-6")
            context.stroke(p, with: .color(color), style: featherStroke)

        case .featherSettings:
            let c = Path(ellipseIn: CGRect(x: 9, y: 9, width: 6, height: 6))
            let gear = SVGPathParser.parseRaw("M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1 0 2.83 2 2 0 0 1-2.83 0l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-2 2 2 2 0 0 1-2-2v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83 0 2 2 0 0 1 0-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1-2-2 2 2 0 0 1 2-2h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 0-2.83 2 2 0 0 1 2.83 0l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 2-2 2 2 0 0 1 2 2v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 0 2 2 0 0 1 0 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 2 2 2 2 0 0 1-2 2h-.09a1.65 1.65 0 0 0-1.51 1z")
            context.stroke(c, with: .color(color), style: featherStroke)
            context.stroke(gear, with: .color(color), style: featherStroke)

        case .mciTranslate:
            let p = SVGPathParser.parseRaw("M12.87 15.07l-2.54-2.51.03-.03A17.52 17.52 0 0 0 14.07 6H17V4h-7V2H8v2H1v1.99h11.17C11.5 7.92 10.44 9.75 9 11.35 8.07 10.32 7.3 9.19 6.69 8h-2c.73 1.63 1.73 3.17 2.98 4.56l-5.09 5.02L4 19l5-5 3.11 3.11.76-2.04zM18.5 10h-2L12 22h2l1.12-3h4.75L21 22h2l-4.5-12zm-2.62 7l1.62-4.33L19.12 17h-3.24z")
            context.fill(p, with: .color(color), style: FillStyle(eoFill: true))

        case .mciFileTreeOutline:
            let p = SVGPathParser.parseRaw("M12 13H7v5h5v2H5V10h2v1h5v2M8 4v2H4V4h4m2-2H2v6h8V2m10 9v2h-4v-2h4m2-2h-8v6h8V9m-2 9v2h-4v-2h4m2-2h-8v6h8v-6Z")
            context.fill(p, with: .color(color), style: FillStyle(eoFill: true))
        }
    }

    private var featherStroke: StrokeStyle {
        StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
    }

    private func strokeRect(_ rect: CGRect, rx: CGFloat, width: CGFloat, opacity: Double, in context: inout GraphicsContext) {
        let p = Path(roundedRect: rect, cornerRadius: rx, style: .continuous)
        context.stroke(p, with: .color(color.opacity(opacity)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func fillRect(_ rect: CGRect, rx: CGFloat, opacity: Double, in context: inout GraphicsContext) {
        let p = Path(roundedRect: rect, cornerRadius: rx, style: .continuous)
        context.fill(p, with: .color(color.opacity(opacity)))
    }

    private func strokeLine(
        from: CGPoint,
        to: CGPoint,
        width: CGFloat,
        opacity: Double,
        cap: CGLineCap = .round,
        in context: inout GraphicsContext
    ) {
        var p = Path()
        p.move(to: from)
        p.addLine(to: to)
        context.stroke(p, with: .color(color.opacity(opacity)), style: StrokeStyle(lineWidth: width, lineCap: cap, lineJoin: .round))
    }
}

// MARK: - Top + Left + Right Hairline Sheet Border (`AdaptiveActionSheet.tsx`)

/// Strokes ONLY the top, top-rounded corners, and left/right edges (open flush bottom).
private struct BayaanSheetTopSideBorderShape: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = min(radius, min(rect.width, rect.height) * 0.5)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + r, y: rect.minY),
            control: CGPoint(x: rect.minX, y: rect.minY)
        )
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + r),
            control: CGPoint(x: rect.maxX, y: rect.minY)
        )
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return p
    }
}

// MARK: - Non-Greedy Max-Height Capping Layout (`[SYS-R2-01]`)

/// Caps a view's height to `maxHeight` while strictly hugging its intrinsic content height.
/// Unlike `.frame(maxHeight:)` (which greedily expands `_FlexFrameLayout` to `maxHeight` before
/// `.background(...)` paints), this layout proposes `maxHeight` to its child and adopts
/// `min(childSize.height, maxHeight)` verbatim so compact sheets hug their content cleanly.
internal struct BayaanMaxHeightCapLayout: Layout {
    let maxHeight: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let cap = max(0, maxHeight)
        let measured = child.sizeThatFits(
            ProposedViewSize(width: proposal.width, height: cap)
        )
        return CGSize(
            width: proposal.width ?? measured.width,
            height: min(measured.height, cap)
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard let child = subviews.first else { return }
        child.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

// MARK: - iOS 26 Edge-to-Edge Sheet Host Adapter (`AdaptiveActionSheet.tsx` Parity)

#if os(iOS)
/// Configures an enclosing `UISheetPresentationController` ONCE per attached host VC so that on
/// iPhone our sheet renders edge-to-edge full width & flush bottom over a transparent container
/// with an exact full-window `Color.black.opacity(0.30)` scrim animated solely via UIKit's
/// `transitionCoordinator` (present + interactive swipe-down dismiss), NO iOS 26 floating inset
/// card chrome, NO `#F5F7F5` backing plate, NO rounded bottom corners, and NO thick system grabber.
private struct BayaanEdgeToEdgeSheetHost: UIViewControllerRepresentable {
    let isPad: Bool
    let onDetectSystemSheet: (Bool) -> Void
    let onBackdropTap: () -> Void

    func makeUIViewController(context: Context) -> HostVC {
        let vc = HostVC()
        vc.isPad = isPad
        vc.onDetectSystemSheet = onDetectSystemSheet
        vc.onBackdropTap = onBackdropTap
        return vc
    }

    func updateUIViewController(_ uiViewController: HostVC, context: Context) {
        uiViewController.isPad = isPad
        uiViewController.onDetectSystemSheet = onDetectSystemSheet
        uiViewController.onBackdropTap = onBackdropTap
        uiViewController.applyConfigurationIfNeeded(fromWillAppear: false)
    }

    final class HostVC: UIViewController {
        private static let backdropScrimAlpha: CGFloat = 0.30

        var isPad: Bool = false
        var onDetectSystemSheet: ((Bool) -> Void)?
        var onBackdropTap: (() -> Void)?

        private var lastReportedSystemSheet: Bool?
        private weak var configuredHost: UIViewController?
        private var configuredIsPad: Bool?
        private var hasCompletedWillAppearPass: Bool = false
        private weak var configuredModalHost: UIViewController?
        private var scrimView: UIView?
        private var isDisappearing: Bool = false

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent == nil {
                resetConfiguredState()
            } else {
                applyConfigurationIfNeeded(fromWillAppear: false)
            }
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            isDisappearing = false
            applyConfigurationIfNeeded(fromWillAppear: true)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            isDisappearing = false
            applyConfigurationIfNeeded(fromWillAppear: false)
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            if let host = configuredHost, host.presentingViewController != nil {
                // Fast O(1) bounds sync only (e.g. rotation / Split View) — NEVER re-walk view
                // hierarchies or mutate sheet detents/layers on per-frame layout passes.
                if !isPad,
                   let scrim = scrimView,
                   let container = scrim.superview,
                   scrim.frame != container.bounds
                {
                    scrim.frame = container.bounds
                }
                return
            }
            applyConfigurationIfNeeded(fromWillAppear: false)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            let host = findSheetHostingController() ?? configuredHost
            guard let host, host.isBeingDismissed || isBeingDismissed else {
                return
            }
            isDisappearing = true
            guard let scrim = scrimView else { return }
            if let coordinator = host.transitionCoordinator ?? transitionCoordinator {
                coordinator.animate(alongsideTransition: { _ in
                    scrim.alpha = 0
                }, completion: { [weak self] context in
                    if context.isCancelled {
                        self?.isDisappearing = false
                        scrim.alpha = 1
                    } else {
                        self?.resetConfiguredState()
                    }
                })
            } else {
                resetConfiguredState()
            }
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            let host = findSheetHostingController() ?? configuredHost
            if host == nil
                || host?.isBeingDismissed == true
                || host?.presentingViewController == nil
                || parent == nil
            {
                resetConfiguredState()
            }
        }

        @objc private func handleScrimTap() {
            onBackdropTap?()
        }

        private func removeScrimView() {
            scrimView?.removeFromSuperview()
            scrimView = nil
        }

        private func resetConfiguredState() {
            removeScrimView()
            configuredHost = nil
            configuredIsPad = nil
            hasCompletedWillAppearPass = false
            configuredModalHost = nil
        }

        private func findSheetHostingController() -> UIViewController? {
            var cursor: UIViewController? = self
            while let current = cursor {
                if let sheet = current.sheetPresentationController,
                   sheet.containerView != nil,
                   current.presentingViewController != nil
                {
                    return current
                }
                cursor = current.parent
            }
            return nil
        }

        private func findModalHostingController() -> UIViewController? {
            var cursor: UIViewController? = self
            while let current = cursor {
                if current.presentingViewController != nil {
                    return current
                }
                cursor = current.parent
            }
            return nil
        }

        func applyConfigurationIfNeeded(fromWillAppear: Bool = false) {
            let hostingVC = findSheetHostingController()
            let hasSystemSheet = hostingVC != nil
            if lastReportedSystemSheet != hasSystemSheet {
                lastReportedSystemSheet = hasSystemSheet
                DispatchQueue.main.async { [weak self] in
                    self?.onDetectSystemSheet?(hasSystemSheet)
                }
            }

            guard let host = hostingVC,
                  let sheet = host.sheetPresentationController,
                  let containerView = sheet.containerView,
                  host.presentingViewController != nil
            else {
                // Transparent overFullScreen / overCurrentContext fallback only (configured ONCE);
                // NEVER touch ancestor root or FullPlayer/Mushaf views for in-hierarchy sheets.
                if !isPad,
                   let modalHost = findModalHostingController(),
                   configuredModalHost !== modalHost,
                   (modalHost.modalPresentationStyle == .overFullScreen
                       || modalHost.modalPresentationStyle == .overCurrentContext)
                {
                    if modalHost.view.backgroundColor != .clear {
                        modalHost.view.backgroundColor = .clear
                    }
                    modalHost.view.isOpaque = false
                    configuredModalHost = modalHost
                }
                return
            }

            // Skip all UIKit view-hierarchy walking & detent/layer mutations once this attached
            // host VC has been configured (allowing at most one verification pass in viewWillAppear
            // to catch backing plates created between didMove(toParent:) and viewWillAppear(_:)).
            if configuredHost === host, configuredIsPad == isPad {
                if !fromWillAppear || hasCompletedWillAppearPass {
                    if !isPad,
                       let scrim = scrimView,
                       scrim.superview === containerView,
                       scrim.frame != containerView.bounds
                    {
                        scrim.frame = containerView.bounds
                    }
                    return
                }
            } else {
                // Attached to a new host VC (or idiom changed) — clean up any stale scrim.
                if configuredHost != nil {
                    removeScrimView()
                }
                hasCompletedWillAppearPass = false
            }

            if sheet.prefersGrabberVisible {
                sheet.prefersGrabberVisible = false
            }

            if isPad {
                removeScrimView()
                if sheet.preferredCornerRadius != 20 {
                    sheet.preferredCornerRadius = 20
                }
                configuredHost = host
                configuredIsPad = true
                if fromWillAppear {
                    hasCompletedWillAppearPass = true
                }
                return
            }

            guard !host.isBeingDismissed, !isDisappearing else {
                return
            }

            // iPhone: force edge-attached full-width transparent container ONCE at attach/willAppear
            // so GeometryReader receives full height immediately (preventing frame-1 layout jumps)
            // and UIKit's native 120 Hz UISheetPresentationController handles interactive drag cleanly.
            if sheet.preferredCornerRadius != 0 {
                sheet.preferredCornerRadius = 0
            }
            let needsLargeDetent = sheet.detents.count != 1
                || sheet.detents.first?.identifier != .large
                || sheet.selectedDetentIdentifier != .large
            if needsLargeDetent {
                sheet.detents = [.large()]
                sheet.selectedDetentIdentifier = .large
            }
            if sheet.largestUndimmedDetentIdentifier != .large {
                sheet.largestUndimmedDetentIdentifier = .large
            }

            // Strip opaque/glass backing plates and clipping strictly between host.view and
            // sheet.containerView (verified non-nil & modal-presented above — never crosses UIWindow).
            var cursorView: UIView? = host.view
            while let current = cursorView, current !== containerView {
                if current is UIWindow {
                    break
                }
                if current.backgroundColor != .clear {
                    current.backgroundColor = .clear
                }
                current.isOpaque = false
                current.clipsToBounds = false
                current.layer.masksToBounds = false
                current.layer.shadowOpacity = 0
                if current.layer.mask != nil {
                    current.layer.mask = nil
                }
                if let effectView = current as? UIVisualEffectView {
                    if effectView.effect != nil {
                        effectView.effect = nil
                    }
                    effectView.contentView.backgroundColor = .clear
                }
                if let parent = current.superview, parent !== containerView, !(parent is UIWindow),
                   let idx = parent.subviews.firstIndex(of: current)
                {
                    for sibling in parent.subviews.prefix(idx) {
                        if !sibling.isHidden {
                            sibling.isHidden = true
                        }
                        if sibling.alpha != 0 {
                            sibling.alpha = 0
                        }
                        if sibling.backgroundColor != .clear {
                            sibling.backgroundColor = .clear
                        }
                        if let effectSibling = sibling as? UIVisualEffectView, effectSibling.effect != nil {
                            effectSibling.effect = nil
                        }
                    }
                }
                cursorView = current.superview
            }

            // Install a single full-window rgba(0,0,0,0.30) scrim inside sheet.containerView
            // directly behind sheet.presentedView, animated solely via transitionCoordinator.
            guard let presentedView = sheet.presentedView,
                  presentedView.superview === containerView
            else {
                return
            }

            let coordinator = host.transitionCoordinator ?? transitionCoordinator
            // If didMove(toParent:) fires while presentation is starting but before UIKit attaches
            // transitionCoordinator, wait for viewWillAppear(_:) to insert the scrim so it fades
            // in smoothly alongside the sheet rather than flashing opaque on frame 0.
            if !fromWillAppear, scrimView == nil, host.isBeingPresented, coordinator == nil {
                return
            }

            let scrim: UIView
            let createdNow: Bool
            if let existing = scrimView {
                scrim = existing
                createdNow = false
            } else {
                let v = UIView(frame: containerView.bounds)
                v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                v.backgroundColor = UIColor.black.withAlphaComponent(Self.backdropScrimAlpha)
                v.isUserInteractionEnabled = true
                let tap = UITapGestureRecognizer(target: self, action: #selector(handleScrimTap))
                v.addGestureRecognizer(tap)
                scrimView = v
                scrim = v
                createdNow = true
            }

            if scrim.frame != containerView.bounds {
                scrim.frame = containerView.bounds
            }
            if scrim.superview !== containerView {
                containerView.insertSubview(scrim, belowSubview: presentedView)
            } else if let scrimIdx = containerView.subviews.firstIndex(of: scrim),
                      let presIdx = containerView.subviews.firstIndex(of: presentedView),
                      scrimIdx > presIdx
            {
                containerView.insertSubview(scrim, belowSubview: presentedView)
            }

            if createdNow {
                if let coordinator {
                    scrim.alpha = 0
                    coordinator.animate(alongsideTransition: { _ in
                        scrim.alpha = 1
                    })
                } else {
                    scrim.alpha = 1
                }
            }

            configuredHost = host
            configuredIsPad = false
            if fromWillAppear {
                hasCompletedWillAppearPass = true
            }
        }
    }
}
#endif

// MARK: - Production Edge-to-Edge Action Sheet Container (`AdaptiveActionSheet.tsx` 1:1)

/// Production 1:1 `origin/develop` `AdaptiveActionSheet` container:
/// - **iPhone**: edge-to-edge full width, flush bottom, top-only `@ms(20)` continuous corners,
///   optional `0.5pt Color(text).alpha(0.08)` top/side hairline border, `@ms(40) x 2.5pt`
///   `Color(text).alpha(0.30)` drag handle, exact intrinsic height hugging (capped at safe-area top),
///   `Color.black.opacity(0.30)` scrim, tap-backdrop & interactive drag-to-dismiss spring.
/// - **iPad**: centered `maxWidth: 560, maxHeight: 760, radius: 20` card matching `TabletSheet`.
public struct BayaanActionSheetContainer<Content: View>: View {
    private static var inlineOverlayCoordinateSpace: String { "bayaan_inline_sheet_overlay" }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let backgroundColor: Color
    public let textColor: Color
    public let showDragIndicator: Bool
    public let showHairlineBorder: Bool
    public let fixedHeightFraction: CGFloat?
    public let maxHeightFraction: CGFloat?
    public let dismissAccessibilityIdentifier: String?
    public let isInHierarchy: Bool
    public let onDismiss: (() -> Void)?
    public let content: () -> Content

    @State private var isInsideSystemSheet: Bool
    @State private var isPresentedVisual: Bool
    @State private var isDismissingInline: Bool = false
    @State private var dragOffset: CGFloat = 0
    @State private var isDraggingSheet: Bool = false
    @State private var dragGestureRejected: Bool = false
    @State private var measuredCardHeight: CGFloat = 0
    @State private var presentTask: Task<Void, Never>?
    @State private var dismissTask: Task<Void, Never>?

    public init(
        backgroundColor: Color,
        textColor: Color,
        showDragIndicator: Bool = true,
        showHairlineBorder: Bool = true,
        fixedHeightFraction: CGFloat? = nil,
        dismissAccessibilityIdentifier: String? = nil,
        onDismiss: (() -> Void)? = nil,
        maxHeightFraction: CGFloat? = nil,
        isInHierarchy: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.backgroundColor = backgroundColor
        self.textColor = textColor
        self.showDragIndicator = showDragIndicator
        self.showHairlineBorder = showHairlineBorder
        self.fixedHeightFraction = fixedHeightFraction
        self.maxHeightFraction = maxHeightFraction
        self.dismissAccessibilityIdentifier = dismissAccessibilityIdentifier
        self.isInHierarchy = isInHierarchy
        self.onDismiss = onDismiss
        self.content = content
        self._isInsideSystemSheet = State(initialValue: !isInHierarchy)
        self._isPresentedVisual = State(initialValue: !isInHierarchy)
    }

    private var isPad: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }

    private var topRadius: CGFloat {
        BayaanScale.ms(20)
    }

    private var handleWidth: CGFloat {
        BayaanScale.ms(40)
    }

    private var inlinePresentAnimation: Animation {
        reduceMotion
            ? .easeOut(duration: 0.18)
            : .spring(response: 0.28, dampingFraction: 0.90)
    }

    private var inlineDismissAnimation: Animation {
        reduceMotion
            ? .easeOut(duration: 0.16)
            : .spring(response: 0.26, dampingFraction: 0.94)
    }

    private var inlineScrimOpacity: Double {
        guard !isInsideSystemSheet, isPresentedVisual else { return 0 }
        let denom = max(measuredCardHeight > 0 ? measuredCardHeight : 300.0, 220.0)
        let dragProgress = min(1.0, max(0.0, Double(dragOffset / denom)))
        return 0.30 * (1.0 - dragProgress)
    }

    private func invokeDismissCallback() {
        if let onDismiss {
            onDismiss()
        } else {
            dismiss()
        }
    }

    private func triggerDismiss() {
        if isInsideSystemSheet {
            invokeDismissCallback()
        } else {
            dismissInlineAnimated()
        }
    }

    private func dismissInlineAnimated() {
        guard !isDismissingInline else { return }
        isDismissingInline = true
        presentTask?.cancel()
        presentTask = nil

        withAnimation(inlineDismissAnimation) {
            isPresentedVisual = false
            dragOffset = 0
        }

        let delayMs: UInt64 = reduceMotion ? 170 : 250
        dismissTask?.cancel()
        dismissTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled else { return }
            invokeDismissCallback()
        }
    }

    public var body: some View {
        let baseContent = Group {
            if isPad {
                tabletBody
            } else {
                phoneBody
            }
        }
        .onAppear {
            guard isInHierarchy, !isPresentedVisual, !isDismissingInline else { return }
            presentTask?.cancel()
            presentTask = Task { @MainActor in
                // Let frame 0 commit offscreen (scrim 0, card below bottom) before springing in
                // so inline sheets never exhibit a 1-frame scrim flash or pop-in.
                guard !Task.isCancelled, !isDismissingInline else { return }
                withAnimation(inlinePresentAnimation) {
                    isPresentedVisual = true
                }
            }
        }
        .onDisappear {
            presentTask?.cancel()
            presentTask = nil
            dismissTask?.cancel()
            dismissTask = nil
        }

        #if os(iOS)
        if isInHierarchy {
            // In-hierarchy overlay: NEVER mount BayaanEdgeToEdgeSheetHost or system sheet chrome.
            baseContent
        } else {
            Group {
                if isPad {
                    baseContent
                        .presentationBackground(backgroundColor)
                        .presentationCornerRadius(20)
                } else {
                    baseContent
                        .presentationBackground(.clear)
                        .presentationCornerRadius(0)
                }
            }
            .presentationDragIndicator(.hidden)
            .background {
                BayaanEdgeToEdgeSheetHost(
                    isPad: isPad,
                    onDetectSystemSheet: { detected in
                        if isInsideSystemSheet != detected {
                            isInsideSystemSheet = detected
                        }
                    },
                    onBackdropTap: {
                        triggerDismiss()
                    }
                )
                .frame(width: 0, height: 0)
            }
        }
        #else
        baseContent
            .presentationDragIndicator(.hidden)
        #endif
    }

    private func activeWindowMetrics(fallbackHeight: CGFloat, fallbackBottomSafe: CGFloat) -> (height: CGFloat, topSafe: CGFloat, bottomSafe: CGFloat) {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        let keyWindow = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
        let h = keyWindow?.bounds.height ?? scene?.screen.bounds.height ?? fallbackHeight
        let top = keyWindow?.safeAreaInsets.top ?? 0
        let bot = keyWindow?.safeAreaInsets.bottom ?? fallbackBottomSafe
        return (h, top, bot)
        #else
        return (fallbackHeight, 0, fallbackBottomSafe)
        #endif
    }

    private var phoneBody: some View {
        GeometryReader { proxy in
            let bottomSafe = proxy.safeAreaInsets.bottom
            let fullHeight = proxy.size.height + bottomSafe
            let metrics = activeWindowMetrics(fallbackHeight: fullHeight, fallbackBottomSafe: bottomSafe)
            // Match `react-native-actions-sheet` (`drawUnderStatusBar = false`): max height reaches
            // right up to `window.safeAreaInsets.top` (e.g. y = 62pt / 186px on iPhone 16 Pro).
            let maxAllowedHeight = metrics.height > 0 ? max(1, metrics.height - metrics.topSafe) : fullHeight
            let targetHeight: CGFloat? = fixedHeightFraction.map { fraction in
                min(maxAllowedHeight, metrics.height * fraction)
            }
            let maxCardHeight: CGFloat = {
                if let targetHeight {
                    return targetHeight
                }
                if let maxHeightFraction {
                    return min(maxAllowedHeight, metrics.height * maxHeightFraction)
                }
                return maxAllowedHeight
            }()
            let effectiveCardHeight = targetHeight ?? (measuredCardHeight > 0 ? measuredCardHeight : maxCardHeight)
            let slideDistance = max(effectiveCardHeight + 16, 260)
            // System `.sheet`: zero custom offset — UIKit's UISheetPresentationController owns
            // interactive 120 Hz presentation/drag/dismiss physics with zero double-drag fighting.
            let cardOffsetY: CGFloat = isInsideSystemSheet
                ? 0
                : (isPresentedVisual ? max(0, dragOffset) : slideDistance)

            ZStack(alignment: .bottom) {
                Color.clear
                    .frame(width: proxy.size.width, height: fullHeight)
                    .background {
                        if !isInsideSystemSheet {
                            Color.black
                                .opacity(inlineScrimOpacity)
                                .ignoresSafeArea()
                        }
                    }
                    .contentShape(Rectangle())
                    .allowsHitTesting(!isDismissingInline)
                    .onTapGesture {
                        triggerDismiss()
                    }

                phoneCard(
                    targetHeight: targetHeight,
                    maxCardHeight: maxCardHeight,
                    bottomSafe: bottomSafe,
                    fullHeight: fullHeight,
                    effectiveCardHeight: effectiveCardHeight,
                    cardOffsetY: cardOffsetY
                )
            }
            .frame(width: proxy.size.width, height: fullHeight, alignment: .bottom)
            .coordinateSpace(name: Self.inlineOverlayCoordinateSpace)
        }
    }

    @ViewBuilder
    private func phoneCard(
        targetHeight: CGFloat?,
        maxCardHeight: CGFloat,
        bottomSafe: CGFloat,
        fullHeight: CGFloat,
        effectiveCardHeight: CGFloat,
        cardOffsetY: CGFloat
    ) -> some View {
        let baseCard = sizedPhoneCard(targetHeight: targetHeight, maxCardHeight: maxCardHeight) {
            VStack(spacing: 0) {
                if showDragIndicator {
                    dragHandleView
                }
                content()
                Color.clear
                    .frame(height: bottomSafe)
                    .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity)
        }
        .background(backgroundColor)
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: topRadius,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: topRadius,
                style: .continuous
            )
        )
        .overlay {
            if showHairlineBorder {
                BayaanSheetTopSideBorderShape(radius: topRadius)
                    .stroke(textColor.opacity(0.08), lineWidth: 0.5)
            }
        }
        .onGeometryChange(for: CGFloat.self) { geo in
            geo.size.height
        } action: { newHeight in
            guard !isInsideSystemSheet, newHeight > 0 else { return }
            if abs(measuredCardHeight - newHeight) > 0.5 {
                measuredCardHeight = newHeight
            }
        }

        if isInsideSystemSheet {
            // System `.sheet`: no custom DragGesture, no custom offset — pure 120 Hz UIKit sheet.
            baseCard
        } else {
            baseCard
                .simultaneousGesture(
                    inlineHeaderDragGesture(
                        fullHeight: fullHeight,
                        cardHeight: effectiveCardHeight
                    )
                )
                .offset(y: cardOffsetY)
        }
    }

    @ViewBuilder
    private func sizedPhoneCard<CardContent: View>(
        targetHeight: CGFloat?,
        maxCardHeight: CGFloat,
        @ViewBuilder card: () -> CardContent
    ) -> some View {
        if let targetHeight {
            card()
                .frame(height: targetHeight, alignment: .top)
        } else {
            BayaanMaxHeightCapLayout(maxHeight: maxCardHeight) {
                card()
            }
        }
    }

    private var tabletBody: some View {
        let cardStack = VStack(spacing: 0) {
            if showDragIndicator {
                dragHandleView
            }
            content()
        }
        .frame(maxWidth: 560)

        let metrics = activeWindowMetrics(fallbackHeight: 760, fallbackBottomSafe: 0)
        let tabletTargetHeight: CGFloat? = fixedHeightFraction.map { fraction in
            min(760, metrics.height * fraction)
        }

        let card = Group {
            if let tabletTargetHeight {
                cardStack
                    .frame(idealHeight: tabletTargetHeight, maxHeight: tabletTargetHeight, alignment: .top)
            } else {
                BayaanMaxHeightCapLayout(maxHeight: 760) {
                    cardStack
                }
            }
        }
        .background(backgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(textColor.opacity(0.08), lineWidth: 0.5)
        )

        return Group {
            if isInHierarchy {
                ZStack {
                    Color.black
                        .opacity(inlineScrimOpacity)
                        .ignoresSafeArea()
                        .allowsHitTesting(!isDismissingInline)
                        .onTapGesture {
                            triggerDismiss()
                        }

                    card
                        .opacity(isPresentedVisual ? 1 : 0)
                        .scaleEffect(isPresentedVisual ? 1 : 0.96)
                }
            } else {
                card
            }
        }
    }

    @ViewBuilder
    private var dragHandleView: some View {
        // AdaptiveActionSheet.tsx: paddingTop @ms(8) + indicator top/bottom margin 6pt -> handle at ~14.6pt
        let pill = Capsule()
            .fill(textColor.opacity(0.30))
            .frame(width: handleWidth, height: 2.5)
            .padding(.top, BayaanScale.ms(8) + 6)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())

        if let id = dismissAccessibilityIdentifier {
            Button {
                triggerDismiss()
            } label: {
                pill
            }
            .buttonStyle(.plain)
            .accessibilityLabel(language == .ar ? "تم" : "Done")
            .accessibilityIdentifier(id)
        } else {
            pill
        }
    }

    /// Interactive rubber-band drag-to-dismiss (`>= 0`) exclusively for in-hierarchy / non-system
    /// overlays. Operates in the stationary overlay coordinate space so card offset changes never
    /// cause drag oscillation, and limits initiation to the drag handle + header band so nested
    /// `ScrollView` content scrolls unobstructed.
    private func inlineHeaderDragGesture(fullHeight: CGFloat, cardHeight: CGFloat) -> some Gesture {
        let headerZoneHeight: CGFloat = (showDragIndicator ? BayaanScale.ms(26) : 0) + BayaanScale.ms(64)
        let cardTopY = max(0, fullHeight - cardHeight)

        return DragGesture(minimumDistance: 8, coordinateSpace: .named(Self.inlineOverlayCoordinateSpace))
            .onChanged { value in
                guard !isDismissingInline else { return }
                if !isDraggingSheet {
                    guard !dragGestureRejected else { return }
                    guard value.startLocation.y >= cardTopY - 8,
                          value.startLocation.y <= cardTopY + headerZoneHeight
                    else {
                        dragGestureRejected = true
                        return
                    }
                    let dx = abs(value.translation.width)
                    let dy = value.translation.height
                    if dx > 10 && dx > abs(dy) {
                        dragGestureRejected = true
                        return
                    }
                    if dy > 4 && abs(dy) >= dx {
                        isDraggingSheet = true
                    } else {
                        return
                    }
                }
                dragOffset = max(0, value.translation.height)
            }
            .onEnded { value in
                let wasDragging = isDraggingSheet
                isDraggingSheet = false
                dragGestureRejected = false
                guard wasDragging, !isDismissingInline else { return }

                let dismissThreshold = min(120, max(72, cardHeight * 0.28))
                let shouldDismiss = value.translation.height > dismissThreshold
                    || value.predictedEndTranslation.height > max(180, dismissThreshold * 1.8)
                if shouldDismiss {
                    dismissInlineAnimated()
                } else {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                        dragOffset = 0
                    }
                }
            }
    }
}

// MARK: - Standard Titled Modal Sheet (`BayaanModalSheet`, Backward-Compatible)

/// Production modal bottom sheet container (`@ms(20)` top radius, `theme.background`, `8%` hairline edge,
/// `@ms(40) x 2.5pt` handle, `1px alpha(0.06)` header bottom divider).
public struct BayaanModalSheet<Content: View>: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let title: String
    public let subtitle: String?
    public let showDragIndicator: Bool
    public let content: () -> Content

    public init(
        title: String,
        subtitle: String? = nil,
        showDragIndicator: Bool = true,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.showDragIndicator = showDragIndicator
        self.content = content
    }

    public var body: some View {
        let topRadius = BayaanScale.ms(20)
        VStack(spacing: 0) {
            if showDragIndicator {
                Capsule()
                    .fill(theme.text.opacity(0.30))
                    .frame(
                        width: BayaanScale.ms(40),
                        height: BayaanLayoutMetrics.sheetHandleHeight
                    )
                    .padding(.top, BayaanScale.ms(8) + 6)
                    .padding(.bottom, 6)
            }

            VStack(spacing: BayaanScale.ms(4)) {
                Text(title)
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, BayaanScale.ms(14))
            .padding(.horizontal, BayaanScale.ms(20))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(theme.text.opacity(0.06))
                    .frame(height: 1)
            }

            content()
        }
        .frame(maxWidth: .infinity)
        .background(theme.background)
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: topRadius,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: topRadius,
                style: .continuous
            )
        )
        .overlay(
            BayaanSheetTopSideBorderShape(radius: topRadius)
                .stroke(theme.text.opacity(0.08), lineWidth: 0.5)
        )
        .presentationDragIndicator(.hidden)
        #if os(iOS)
        .presentationBackground(theme.background)
        .presentationCornerRadius(topRadius)
        #endif
    }
}
