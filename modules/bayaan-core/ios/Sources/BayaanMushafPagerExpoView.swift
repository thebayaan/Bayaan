import CoreGraphics
import ExpoModulesCore
import Foundation
import UIKit

private enum BayaanBookEdgeConstants {
    static let borderRadius: CGFloat = 40
    static let lineSpacing: CGFloat = 4
    static let horizontalInset: CGFloat = 4
    static let pageEdgeInnerMargin: CGFloat = 2
    static let pageEdgeOuterMargin: CGFloat = 14
}

/// Renders the rounded page card backdrop behind the Mushaf canvas in Book layout
/// (or solid full-bleed `cardColor` in Fullscreen layout).
private final class BayaanBookCardBackdropView: UIView {
    var isBookLayout: Bool = true { didSet { if oldValue != isBookLayout { setNeedsDisplay() } } }
    var isRightPage: Bool = true { didSet { if oldValue != isRightPage { setNeedsDisplay() } } }
    var symmetricEdges: Bool = false { didSet { if oldValue != symmetricEdges { setNeedsDisplay() } } }
    var safeAreaTop: CGFloat = 0 { didSet { if abs(oldValue - safeAreaTop) > 0.25 { setNeedsDisplay() } } }
    var cardColor: UIColor = .systemBackground { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.setFillColor(cardColor.cgColor)

        if !isBookLayout {
            ctx.fill(bounds)
            return
        }

        let inset = BayaanBookEdgeConstants.horizontalInset
        let radius = BayaanBookEdgeConstants.borderRadius
        let top = safeAreaTop
        let height = max(0, bounds.height - top * 2)
        guard height > 0 else { return }

        let cardRect: CGRect
        let corners: UIRectCorner
        if symmetricEdges {
            cardRect = CGRect(x: inset, y: top, width: max(0, bounds.width - inset * 2), height: height)
            corners = .allCorners
        } else if isRightPage {
            cardRect = CGRect(x: 0, y: top, width: max(0, bounds.width - inset), height: height)
            corners = [.topRight, .bottomRight]
        } else {
            cardRect = CGRect(x: inset, y: top, width: max(0, bounds.width - inset), height: height)
            corners = [.topLeft, .bottomLeft]
        }

        let path = UIBezierPath(
            roundedRect: cardRect,
            byRoundingCorners: corners,
            cornerRadii: CGSize(width: radius, height: radius)
        )
        ctx.addPath(path.cgPath)
        ctx.fillPath()
    }
}

/// Renders pixel-exact Book page-edge decoration (`PageEdgeDecoration.tsx`) above the Mushaf canvas:
/// two darkened between-line strips clipped to the outer curve + three 1pt rounded border lines.
private final class BayaanBookEdgeOverlayView: UIView {
    var isBookLayout: Bool = true { didSet { if oldValue != isBookLayout { setNeedsDisplay() } } }
    var isRightPage: Bool = true { didSet { if oldValue != isRightPage { setNeedsDisplay() } } }
    var symmetricEdges: Bool = false { didSet { if oldValue != symmetricEdges { setNeedsDisplay() } } }
    var safeAreaTop: CGFloat = 0 { didSet { if abs(oldValue - safeAreaTop) > 0.25 { setNeedsDisplay() } } }
    var borderColor: UIColor = .separator { didSet { setNeedsDisplay() } }
    var outerStripColor: UIColor = UIColor.black.withAlphaComponent(0.08) { didSet { setNeedsDisplay() } }
    var innerStripColor: UIColor = UIColor.black.withAlphaComponent(0.04) { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard isBookLayout, let ctx = UIGraphicsGetCurrentContext() else { return }

        let inset = BayaanBookEdgeConstants.horizontalInset
        let spacing = BayaanBookEdgeConstants.lineSpacing
        let radius = BayaanBookEdgeConstants.borderRadius
        let top = safeAreaTop
        let height = max(0, bounds.height - top * 2)
        guard height > 2 else { return }

        // 1. Clipped darkened fill strips between consecutive border lines on outer edge(s)
        let clipRect: CGRect
        let clipCorners: UIRectCorner
        if symmetricEdges {
            clipRect = CGRect(x: inset, y: top, width: max(0, bounds.width - inset * 2), height: height)
            clipCorners = .allCorners
        } else if isRightPage {
            clipRect = CGRect(x: 0, y: top, width: max(0, bounds.width - inset), height: height)
            clipCorners = [.topRight, .bottomRight]
        } else {
            clipRect = CGRect(x: inset, y: top, width: max(0, bounds.width - inset), height: height)
            clipCorners = [.topLeft, .bottomLeft]
        }

        ctx.saveGState()
        let clipPath = UIBezierPath(
            roundedRect: clipRect,
            byRoundingCorners: clipCorners,
            cornerRadii: CGSize(width: radius, height: radius)
        )
        ctx.addPath(clipPath.cgPath)
        ctx.clip()

        let stripSpecs: [(offset: CGFloat, color: UIColor)] = [
            (0, outerStripColor),
            (spacing, innerStripColor),
        ]

        for spec in stripSpecs {
            ctx.setFillColor(spec.color.cgColor)
            if symmetricEdges {
                let rightX = clipRect.maxX - spec.offset - spacing
                ctx.fill(CGRect(x: rightX, y: clipRect.minY, width: spacing, height: clipRect.height))
                let leftX = clipRect.minX + spec.offset
                ctx.fill(CGRect(x: leftX, y: clipRect.minY, width: spacing, height: clipRect.height))
            } else if isRightPage {
                let rightX = clipRect.maxX - spec.offset - spacing
                ctx.fill(CGRect(x: rightX, y: clipRect.minY, width: spacing, height: clipRect.height))
            } else {
                let leftX = clipRect.minX + spec.offset
                ctx.fill(CGRect(x: leftX, y: clipRect.minY, width: spacing, height: clipRect.height))
            }
        }
        ctx.restoreGState()

        // 2. Three 1pt border lines (offset = 0, 4, 8) — exact match to PageEdgeDecoration.tsx
        ctx.saveGState()
        ctx.setStrokeColor(borderColor.cgColor)
        ctx.setLineWidth(1.0)

        let topY = top + 0.5
        let bottomY = top + height - 0.5
        let effectiveRadius = min(radius - 0.5, (bottomY - topY) * 0.5)

        for step in 0..<3 {
            let offset = CGFloat(step) * spacing
            if symmetricEdges {
                let x = offset + inset + 0.5
                let w = max(0, bounds.width - 2 * (offset + inset) - 1.0)
                let borderRect = CGRect(x: x, y: topY, width: w, height: bottomY - topY)
                let path = UIBezierPath(roundedRect: borderRect, cornerRadius: effectiveRadius)
                ctx.addPath(path.cgPath)
                ctx.strokePath()
            } else if isRightPage {
                // Open left spine edge: top + right rounded corners + bottom
                let rightX = bounds.width - (offset + inset) - 0.5
                let r = min(effectiveRadius, max(0, rightX))
                let path = CGMutablePath()
                path.move(to: CGPoint(x: 0, y: topY))
                path.addLine(to: CGPoint(x: rightX - r, y: topY))
                path.addArc(
                    center: CGPoint(x: rightX - r, y: topY + r),
                    radius: r,
                    startAngle: -.pi / 2,
                    endAngle: 0,
                    clockwise: false
                )
                path.addLine(to: CGPoint(x: rightX, y: bottomY - r))
                path.addArc(
                    center: CGPoint(x: rightX - r, y: bottomY - r),
                    radius: r,
                    startAngle: 0,
                    endAngle: .pi / 2,
                    clockwise: false
                )
                path.addLine(to: CGPoint(x: 0, y: bottomY))
                ctx.addPath(path)
                ctx.strokePath()
            } else {
                // Open right spine edge: top + left rounded corners + bottom
                let leftX = (offset + inset) + 0.5
                let r = min(effectiveRadius, max(0, bounds.width - leftX))
                let path = CGMutablePath()
                path.move(to: CGPoint(x: bounds.width, y: topY))
                path.addLine(to: CGPoint(x: leftX + r, y: topY))
                path.addArc(
                    center: CGPoint(x: leftX + r, y: topY + r),
                    radius: r,
                    startAngle: -.pi / 2,
                    endAngle: -.pi,
                    clockwise: true
                )
                path.addLine(to: CGPoint(x: leftX, y: bottomY - r))
                path.addArc(
                    center: CGPoint(x: leftX + r, y: bottomY - r),
                    radius: r,
                    startAngle: .pi,
                    endAngle: .pi / 2,
                    clockwise: true
                )
                path.addLine(to: CGPoint(x: bounds.width, y: bottomY))
                ctx.addPath(path)
                ctx.strokePath()
            }
        }
        ctx.restoreGState()
    }
}

private struct PagerPageOverlayData {
    var lineCharColors: [Int: [UInt32: CGColor]] = [:]
    var lineHighlights: [Int: [LineHighlightBand]] = [:]
}

private struct PagerRenderConfig {
    var script: MushafScript = .madani1421
    var scriptRaw: String = "madani_1421"
    var rewayah: RewayahId = .hafs
    var rewayahRaw: String = "hafs"
    var darkMode: Bool = false
    var tajweedEnabled: Bool = false
    var arabicTextWeight: String = "normal"
    var isBookLayout: Bool = true
    var symmetricEdges: Bool = false
    var centerShortPages: Bool = true

    var textColor: UIColor = .label
    var dividerColor: UIColor = .secondaryLabel
    var labelColor: UIColor = .secondaryLabel
    var borderColor: UIColor = .separator
    var cardColor: UIColor = .systemBackground
    var bgColor: UIColor = .secondarySystemBackground
    var outerStripColor: UIColor = UIColor.black.withAlphaComponent(0.08)
    var innerStripColor: UIColor = UIColor.black.withAlphaComponent(0.04)

    var pageWidth: CGFloat = 390
    var pageOffsetX: CGFloat = 0
    var contentWidth: CGFloat = 374
    var contentHeight: CGFloat = 620
    var baseLineHeight: CGFloat = 41
    var paddingHorizontal: CGFloat = 8
    var paddingTop: CGFloat = 130
    var safeAreaTop: CGFloat = 0
    var labelTop: CGFloat = 100
    var pageNumberBottom: CGFloat = 65
}

private final class BayaanMushafPagerCell: UICollectionViewCell {
    static let reuseId = "BayaanMushafPagerCell"

    private let pageContainer = UIView()
    private let backdropView = BayaanBookCardBackdropView()
    let canvasView = BayaanMushafCanvasView()
    private let edgeOverlayView = BayaanBookEdgeOverlayView()

    private let surahLabel = UILabel()
    private let juzLabel = UILabel()
    private let pageNumberLabel = UILabel()

    private(set) var boundPageNumber: Int = 0
    private var shapeGeneration: UInt64 = 0
    private var lastShapeKey: BayaanShapeCacheKey?
    private var currentConfig = PagerRenderConfig()

    var onPageReady: ((Int, Bool) -> Void)?

    private static let labelFont: UIFont = {
        UIFont(name: "Manrope-Regular", size: 12) ?? UIFont.systemFont(ofSize: 12, weight: .regular)
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.clipsToBounds = true
        pageContainer.clipsToBounds = false
        contentView.addSubview(pageContainer)

        pageContainer.addSubview(backdropView)
        pageContainer.addSubview(canvasView)
        pageContainer.addSubview(edgeOverlayView)

        for label in [surahLabel, juzLabel, pageNumberLabel] {
            label.font = Self.labelFont
            label.numberOfLines = 1
            label.isUserInteractionEnabled = false
            label.backgroundColor = .clear
            pageContainer.addSubview(label)
        }
        surahLabel.textAlignment = .left
        surahLabel.lineBreakMode = .byTruncatingTail
        juzLabel.textAlignment = .right
        pageNumberLabel.textAlignment = .center
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        shapeGeneration &+= 1
        lastShapeKey = nil
        boundPageNumber = 0
        canvasView.state.shapedPage = nil
        canvasView.state.lineCharColors = [:]
        canvasView.state.lineHighlights = [:]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutPageSubviews()
    }

    private func layoutPageSubviews() {
        let pageW = currentConfig.pageWidth > 1 ? currentConfig.pageWidth : contentView.bounds.width
        let pageH = contentView.bounds.height
        pageContainer.frame = CGRect(x: currentConfig.pageOffsetX, y: 0, width: pageW, height: pageH)
        let containerBounds = pageContainer.bounds

        backdropView.frame = containerBounds
        canvasView.frame = containerBounds
        edgeOverlayView.frame = containerBounds

        let isRightPage = (boundPageNumber % 2) == 1
        let useSymmetric = currentConfig.isBookLayout && currentConfig.symmetricEdges
        let rawMarginLeft: CGFloat = isRightPage
            ? BayaanBookEdgeConstants.pageEdgeInnerMargin
            : BayaanBookEdgeConstants.pageEdgeOuterMargin

        let effectiveLabelLeft: CGFloat = (currentConfig.isBookLayout && !useSymmetric)
            ? (rawMarginLeft + 8)
            : (currentConfig.paddingHorizontal + 8)
        let effectiveOuterMargin: CGFloat = (currentConfig.isBookLayout && !useSymmetric)
            ? (pageW - rawMarginLeft - currentConfig.contentWidth)
            : currentConfig.paddingHorizontal
        let effectiveLabelRightInset = effectiveOuterMargin + 8

        juzLabel.sizeToFit()
        let juzW = ceil(juzLabel.bounds.width)
        let juzH = max(16, ceil(juzLabel.bounds.height))
        juzLabel.frame = CGRect(
            x: max(0, pageW - effectiveLabelRightInset - juzW),
            y: currentConfig.labelTop,
            width: juzW,
            height: juzH
        )

        surahLabel.sizeToFit()
        let surahH = max(16, ceil(surahLabel.bounds.height))
        let maxSurahW = max(20, juzLabel.frame.minX - effectiveLabelLeft - 8)
        surahLabel.frame = CGRect(
            x: effectiveLabelLeft,
            y: currentConfig.labelTop,
            width: min(ceil(surahLabel.bounds.width), maxSurahW),
            height: surahH
        )

        pageNumberLabel.sizeToFit()
        let pageNumH = max(16, ceil(pageNumberLabel.bounds.height))
        pageNumberLabel.frame = CGRect(
            x: 0,
            y: pageH - currentConfig.pageNumberBottom - pageNumH,
            width: pageW,
            height: pageNumH
        )
    }

    func configure(
        pageNumber: Int,
        config: PagerRenderConfig,
        surahText: String,
        juzText: String,
        pageText: String,
        overlay: PagerPageOverlayData?
    ) {
        boundPageNumber = pageNumber
        currentConfig = config

        let isRightPage = (pageNumber % 2) == 1
        let useSymmetric = config.isBookLayout && config.symmetricEdges
        let rawMarginLeft: CGFloat = isRightPage
            ? BayaanBookEdgeConstants.pageEdgeInnerMargin
            : BayaanBookEdgeConstants.pageEdgeOuterMargin
        let effectiveMarginLeft: CGFloat = (config.isBookLayout && !useSymmetric)
            ? rawMarginLeft
            : config.paddingHorizontal

        contentView.backgroundColor = config.isBookLayout ? config.bgColor : config.cardColor

        backdropView.isBookLayout = config.isBookLayout
        backdropView.isRightPage = isRightPage
        backdropView.symmetricEdges = useSymmetric
        backdropView.safeAreaTop = config.safeAreaTop
        backdropView.cardColor = config.cardColor

        edgeOverlayView.isBookLayout = config.isBookLayout
        edgeOverlayView.isRightPage = isRightPage
        edgeOverlayView.symmetricEdges = useSymmetric
        edgeOverlayView.safeAreaTop = config.safeAreaTop
        edgeOverlayView.borderColor = config.borderColor
        edgeOverlayView.outerStripColor = config.outerStripColor
        edgeOverlayView.innerStripColor = config.innerStripColor

        surahLabel.text = surahText
        surahLabel.textColor = config.labelColor
        juzLabel.text = juzText
        juzLabel.textColor = config.labelColor
        pageNumberLabel.text = pageText
        pageNumberLabel.textColor = config.labelColor

        var state = canvasView.state
        state.textColor = config.textColor
        state.dividerColor = config.dividerColor
        state.backgroundColor = nil
        state.darkMode = config.darkMode
        state.tajweedEnabled = config.tajweedEnabled
        state.arabicTextWeight = config.arabicTextWeight
        state.disableShortPageCentering = !config.centerShortPages
        state.contentWidth = config.contentWidth
        state.contentHeight = config.contentHeight
        state.contentMarginLeft = effectiveMarginLeft
        state.paddingTop = config.paddingTop
        state.paddingHorizontal = config.paddingHorizontal
        state.baseLineHeight = config.baseLineHeight
        state.useUnifiedLineHighlights = true
        state.lineCharColors = overlay?.lineCharColors ?? [:]
        state.lineHighlights = overlay?.lineHighlights ?? [:]
        canvasView.state = state

        layoutPageSubviews()
        requestShapeIfNeeded(pageNumber: pageNumber, config: config)
    }

    func applyOverlay(_ overlay: PagerPageOverlayData?) {
        var state = canvasView.state
        state.useUnifiedLineHighlights = true
        state.lineCharColors = overlay?.lineCharColors ?? [:]
        state.lineHighlights = overlay?.lineHighlights ?? [:]
        canvasView.state = state
    }

    private func requestShapeIfNeeded(pageNumber: Int, config: PagerRenderConfig) {
        let host = BayaanCoreEngineHost.shared
        let maxPage = config.script == .indoPak ? 610 : 604
        let page = UInt16(max(1, min(maxPage, pageNumber)))

        let effectiveContentW = Double(config.contentWidth > 120 ? config.contentWidth : max(320, bounds.width - 16))
        let scale = effectiveContentW / 17000.0
        let dkMargin = 400.0 * scale
        let lineWidthPx = Float(max(100.0, effectiveContentW - 2.0 * dkMargin))
        let fontSizePx = Float(max(12.0, 1000.0 * scale * 0.9))

        let key = host.makeCacheKey(
            script: config.script,
            rewayah: config.rewayah,
            page: page,
            widthPx: lineWidthPx,
            fontSizePx: fontSizePx,
            darkMode: config.darkMode,
            tajweedEnabled: config.tajweedEnabled
        )

        if key == lastShapeKey, canvasView.state.shapedPage != nil {
            shapeGeneration &+= 1
            return
        }

        shapeGeneration &+= 1
        let expectedGen = shapeGeneration

        if let hit = host.cachedShapedPage(for: key) {
            lastShapeKey = key
            canvasView.state.shapedPage = hit
            onPageReady?(Int(page), true)
            host.prefetchNeighbors(
                around: page,
                script: config.script,
                rewayah: config.rewayah,
                widthPx: lineWidthPx,
                fontSizePx: fontSizePx,
                darkMode: config.darkMode,
                tajweedEnabled: config.tajweedEnabled
            )
            return
        }

        // Clear stale glyph tree before async fill if switching page/rewayah
        if canvasView.state.shapedPage?.pageNumber != page {
            canvasView.state.shapedPage = nil
        }

        host.shapePageAsync(
            script: config.script,
            rewayah: config.rewayah,
            page: page,
            widthPx: lineWidthPx,
            fontSizePx: fontSizePx,
            darkMode: config.darkMode,
            tajweedEnabled: config.tajweedEnabled
        ) { [weak self] shaped in
            guard let self, self.shapeGeneration == expectedGen else { return }
            self.lastShapeKey = key
            self.canvasView.state.shapedPage = shaped
            if shaped != nil {
                self.onPageReady?(Int(page), false)
            }
        }
    }
}

/// 120Hz native UIKit RTL horizontal Mushaf pager (`UICollectionView` with `isPagingEnabled = true`),
/// backed directly by compiled Rust `rustybuzz` HarfBuzz shaping and CoreGraphics drawing.
public final class BayaanMushafPagerExpoView: ExpoView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    let onPageChanged = EventDispatcher()
    let onTapEmpty = EventDispatcher()
    let onVerseDragStart = EventDispatcher()
    let onVerseDragUpdate = EventDispatcher()
    let onVerseDragEnd = EventDispatcher()
    let onPageReady = EventDispatcher()

    private let layout: UICollectionViewFlowLayout
    private let collectionView: UICollectionView

    private var config = PagerRenderConfig()
    private var initialPage: Int = 1
    private var targetPage: Int = 1
    private var scrollNonce: Int = 0
    private var scrollAnimated: Bool = false
    private var lastAppliedScrollNonce: Int = 0

    private var didApplyInitialScroll: Bool = false
    private var hasReceivedProps: Bool = false
    private var currentReportedPage: Int = 1
    private var lastLaidOutSize: CGSize = .zero

    private var visualConfigDirty: Bool = false
    private var overlaysDirty: Bool = false
    private var pendingProgrammaticTarget: Int?

    private var surahLabels: [String] = []
    private var juzLabels: [String] = []
    private var pageLabels: [String] = []
    private var lastPageLabelsJson: String = ""

    private var pageOverlays: [Int: PagerPageOverlayData] = [:]
    private var lastPageOverlaysJson: String = ""

    private var didLogInitialReady: Bool = false
    private let createdAt = CFAbsoluteTimeGetCurrent()

    private var totalPages: Int {
        config.script == .indoPak ? 610 : 604
    }

    private func pageNumber(forItem index: Int) -> Int {
        max(1, min(totalPages, totalPages - index))
    }

    private func itemIndex(forPage page: Int) -> Int {
        max(0, min(totalPages - 1, totalPages - page))
    }

    public required init(appContext: AppContext? = nil) {
        let flow = UICollectionViewFlowLayout()
        flow.scrollDirection = .horizontal
        flow.minimumLineSpacing = 0
        flow.minimumInteritemSpacing = 0
        self.layout = flow
        self.collectionView = UICollectionView(frame: .zero, collectionViewLayout: flow)

        super.init(appContext: appContext)

        clipsToBounds = true
        backgroundColor = .clear

        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(BayaanMushafPagerCell.self, forCellWithReuseIdentifier: BayaanMushafPagerCell.reuseId)
        collectionView.isPagingEnabled = true
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.showsVerticalScrollIndicator = false
        collectionView.alwaysBounceVertical = false
        collectionView.alwaysBounceHorizontal = true
        collectionView.decelerationRate = .fast
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.semanticContentAttribute = .forceLeftToRight
        collectionView.isPrefetchingEnabled = false
        collectionView.backgroundColor = .clear
        addSubview(collectionView)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 1, bounds.height > 1 else { return }

        let sizeChanged = abs(bounds.width - lastLaidOutSize.width) > 0.5 ||
            abs(bounds.height - lastLaidOutSize.height) > 0.5

        if sizeChanged {
            lastLaidOutSize = bounds.size
            layout.itemSize = bounds.size
            collectionView.frame = bounds
            layout.invalidateLayout()
            collectionView.layoutIfNeeded()

            if didApplyInitialScroll {
                let anchorPage = pendingProgrammaticTarget ?? currentReportedPage
                let x = CGFloat(itemIndex(forPage: anchorPage)) * bounds.width
                collectionView.setContentOffset(CGPoint(x: x, y: 0), animated: false)
            }
        }

        if hasReceivedProps && !didApplyInitialScroll {
            applyInitialScrollPosition()
        }
    }

    private func applyInitialScrollPosition() {
        guard bounds.width > 1, !didApplyInitialScroll else { return }
        let startPage = max(1, min(totalPages, initialPage))
        currentReportedPage = startPage
        didApplyInitialScroll = true
        collectionView.layoutIfNeeded()
        let x = CGFloat(itemIndex(forPage: startPage)) * bounds.width
        collectionView.setContentOffset(CGPoint(x: x, y: 0), animated: false)
        // Ensure visible cells have fresh config after jumping to initialPage
        refreshVisibleCells(fullConfig: true)
    }

    /// Called by Expo 58's `OnViewDidUpdateProps` once ALL props in a React commit are applied.
    func didFinishUpdatingProps() {
        hasReceivedProps = true
        backgroundColor = config.isBookLayout ? config.bgColor : config.cardColor

        if !didApplyInitialScroll && bounds.width > 1 {
            applyInitialScrollPosition()
        }

        // Apply any imperative jump requested via (targetPage, scrollNonce, scrollAnimated)
        if scrollNonce != lastAppliedScrollNonce {
            lastAppliedScrollNonce = scrollNonce
            scrollToPage(targetPage, animated: scrollAnimated)
        }

        if visualConfigDirty {
            visualConfigDirty = false
            overlaysDirty = false
            refreshVisibleCells(fullConfig: true)
        } else if overlaysDirty {
            overlaysDirty = false
            refreshVisibleCells(fullConfig: false)
        }
    }

    private func scrollToPage(_ page: Int, animated: Bool) {
        let clamped = max(1, min(totalPages, page))
        guard bounds.width > 1 else {
            initialPage = clamped
            currentReportedPage = clamped
            return
        }

        let targetX = CGFloat(itemIndex(forPage: clamped)) * bounds.width
        let alreadyThere = abs(collectionView.contentOffset.x - targetX) < 1.0

        if !animated || alreadyThere {
            pendingProgrammaticTarget = nil
            collectionView.setContentOffset(CGPoint(x: targetX, y: 0), animated: false)
            collectionView.layoutIfNeeded()
            if currentReportedPage != clamped {
                currentReportedPage = clamped
                onPageChanged(["pageNumber": clamped])
            }
            refreshVisibleCells(fullConfig: true)
        } else {
            pendingProgrammaticTarget = clamped
            collectionView.setContentOffset(CGPoint(x: targetX, y: 0), animated: true)
        }
    }

    private func refreshVisibleCells(fullConfig: Bool) {
        for cell in collectionView.visibleCells {
            guard let pagerCell = cell as? BayaanMushafPagerCell,
                  let indexPath = collectionView.indexPath(for: cell)
            else { continue }
            let page = pageNumber(forItem: indexPath.item)
            if fullConfig {
                configureCell(pagerCell, forPage: page)
            } else {
                pagerCell.applyOverlay(pageOverlays[page])
            }
        }
    }

    private func configureCell(_ cell: BayaanMushafPagerCell, forPage page: Int) {
        let idx = page - 1
        let surahText = (idx >= 0 && idx < surahLabels.count) ? surahLabels[idx] : ""
        let juzText = (idx >= 0 && idx < juzLabels.count) ? juzLabels[idx] : ""
        let pageText = (idx >= 0 && idx < pageLabels.count) ? pageLabels[idx] : "\(page)"

        cell.onPageReady = { [weak self] readyPage, cacheHit in
            guard let self else { return }
            if !self.didLogInitialReady && readyPage == self.currentReportedPage {
                self.didLogInitialReady = true
                let ms = (CFAbsoluteTimeGetCurrent() - self.createdAt) * 1000.0
                NSLog(
                    "[BayaanCorePerf] NativePager Page %d (%@) ready in %.1fms (cacheHit=%@)",
                    readyPage,
                    self.config.rewayahRaw,
                    ms,
                    cacheHit ? "true" : "false"
                )
            }
            self.onPageReady(["pageNumber": readyPage, "cacheHit": cacheHit])
        }

        cell.canvasView.onTapLineChar = { [weak self, weak cell] lineIndex, charIndex in
            guard let self, let cell else { return }
            self.onTapEmpty([
                "pageNumber": cell.boundPageNumber,
                "lineIndex": lineIndex,
                "charIndex": charIndex,
            ])
        }

        cell.canvasView.onVerseDragStart = { [weak self, weak cell] hit in
            guard let self, let cell else { return }
            self.collectionView.isScrollEnabled = false
            self.onVerseDragStart([
                "pageNumber": cell.boundPageNumber,
                "verseKey": "\(hit.surah):\(hit.ayah)",
                "surah": Int(hit.surah),
                "ayah": Int(hit.ayah),
                "wordPosition": Int(hit.position),
                "lineIndex": hit.lineIndex,
                "charIndex": hit.charIndex,
            ])
        }

        cell.canvasView.onVerseDragUpdate = { [weak self, weak cell] hit in
            guard let self, let cell else { return }
            self.onVerseDragUpdate([
                "pageNumber": cell.boundPageNumber,
                "verseKey": "\(hit.surah):\(hit.ayah)",
                "surah": Int(hit.surah),
                "ayah": Int(hit.ayah),
                "wordPosition": Int(hit.position),
                "lineIndex": hit.lineIndex,
                "charIndex": hit.charIndex,
            ])
        }

        cell.canvasView.onVerseDragEnd = { [weak self, weak cell] hit in
            guard let self, let cell else { return }
            self.collectionView.isScrollEnabled = true
            self.onVerseDragEnd([
                "pageNumber": cell.boundPageNumber,
                "verseKey": "\(hit.surah):\(hit.ayah)",
                "surah": Int(hit.surah),
                "ayah": Int(hit.ayah),
                "wordPosition": Int(hit.position),
                "lineIndex": hit.lineIndex,
                "charIndex": hit.charIndex,
            ])
        }

        cell.configure(
            pageNumber: page,
            config: config,
            surahText: surahText,
            juzText: juzText,
            pageText: pageText,
            overlay: pageOverlays[page]
        )
    }

    // MARK: - UICollectionViewDataSource & Delegate

    public func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        totalPages
    }

    public func collectionView(
        _ collectionView: UICollectionView,
        cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        guard let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: BayaanMushafPagerCell.reuseId,
            for: indexPath
        ) as? BayaanMushafPagerCell else {
            return UICollectionViewCell()
        }
        let page = pageNumber(forItem: indexPath.item)
        configureCell(cell, forPage: page)
        return cell
    }

    public func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        bounds.size
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard didApplyInitialScroll, bounds.width > 1 else { return }
        // Emit immediately at the 50% swipe midpoint ONLY for interactive user gestures
        // (matching RN FlatList's itemVisiblePercentThreshold: 50 without spamming during jumps).
        guard scrollView.isDragging || scrollView.isDecelerating else { return }
        reportPageFromCurrentOffset()
    }

    public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        pendingProgrammaticTarget = nil
        reportPageFromCurrentOffset()
    }

    public func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            pendingProgrammaticTarget = nil
            reportPageFromCurrentOffset()
        }
    }

    public func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        if let target = pendingProgrammaticTarget {
            pendingProgrammaticTarget = nil
            if currentReportedPage != target {
                currentReportedPage = target
                onPageChanged(["pageNumber": target])
            }
        } else {
            reportPageFromCurrentOffset()
        }
    }

    private func reportPageFromCurrentOffset() {
        guard bounds.width > 1 else { return }
        let rawIndex = Int(round(collectionView.contentOffset.x / bounds.width))
        let clampedIndex = max(0, min(totalPages - 1, rawIndex))
        let page = pageNumber(forItem: clampedIndex)
        if page != currentReportedPage {
            currentReportedPage = page
            onPageChanged(["pageNumber": page])
        }
    }

    // MARK: - Prop Setters

    func setInitialPage(_ value: Int) {
        let clamped = max(1, min(610, value))
        if !didApplyInitialScroll {
            initialPage = clamped
            currentReportedPage = clamped
        }
    }

    func setTargetPage(_ value: Int) {
        targetPage = max(1, min(610, value))
    }

    func setScrollNonce(_ value: Int) {
        scrollNonce = value
    }

    func setScrollAnimated(_ value: Bool) {
        scrollAnimated = value
    }

    func setScript(_ value: String?) {
        let nextRaw = value ?? "madani_1421"
        guard nextRaw != config.scriptRaw else { return }
        let oldTotal = totalPages
        config.scriptRaw = nextRaw
        config.script = BayaanCoreEngineHost.parseScript(nextRaw)
        visualConfigDirty = true
        if totalPages != oldTotal {
            collectionView.reloadData()
            if didApplyInitialScroll && bounds.width > 1 {
                let anchor = min(currentReportedPage, totalPages)
                currentReportedPage = anchor
                let x = CGFloat(itemIndex(forPage: anchor)) * bounds.width
                collectionView.setContentOffset(CGPoint(x: x, y: 0), animated: false)
            }
        }
    }

    func setRewayah(_ value: String?) {
        let nextRaw = value ?? "hafs"
        guard nextRaw != config.rewayahRaw else { return }
        config.rewayahRaw = nextRaw
        config.rewayah = BayaanCoreEngineHost.parseRewayah(nextRaw)
        visualConfigDirty = true
    }

    func setDarkMode(_ value: Bool) {
        guard value != config.darkMode else { return }
        config.darkMode = value
        visualConfigDirty = true
    }

    func setTajweedEnabled(_ value: Bool) {
        guard value != config.tajweedEnabled else { return }
        config.tajweedEnabled = value
        visualConfigDirty = true
    }

    func setArabicTextWeight(_ value: String?) {
        let next = value ?? "normal"
        guard next != config.arabicTextWeight else { return }
        config.arabicTextWeight = next
        visualConfigDirty = true
    }

    func setIsBookLayout(_ value: Bool) {
        guard value != config.isBookLayout else { return }
        config.isBookLayout = value
        visualConfigDirty = true
    }

    func setSymmetricEdges(_ value: Bool) {
        guard value != config.symmetricEdges else { return }
        config.symmetricEdges = value
        visualConfigDirty = true
    }

    func setCenterShortPages(_ value: Bool) {
        guard value != config.centerShortPages else { return }
        config.centerShortPages = value
        visualConfigDirty = true
    }

    func setTextColor(_ value: String?) {
        if let c = BayaanColorParser.parse(value) {
            config.textColor = c
            visualConfigDirty = true
        }
    }

    func setDividerColor(_ value: String?) {
        if let c = BayaanColorParser.parse(value) {
            config.dividerColor = c
            visualConfigDirty = true
        }
    }

    func setLabelColor(_ value: String?) {
        if let c = BayaanColorParser.parse(value) {
            config.labelColor = c
            visualConfigDirty = true
        }
    }

    func setBorderColor(_ value: String?) {
        if let c = BayaanColorParser.parse(value) {
            config.borderColor = c
            visualConfigDirty = true
        }
    }

    func setCardColor(_ value: String?) {
        if let c = BayaanColorParser.parse(value) {
            config.cardColor = c
            visualConfigDirty = true
        }
    }

    func setBgColor(_ value: String?) {
        if let c = BayaanColorParser.parse(value) {
            config.bgColor = c
            visualConfigDirty = true
        }
    }

    func setEdgeStripOuterColor(_ value: String?) {
        if let c = BayaanColorParser.parse(value) {
            config.outerStripColor = c
            visualConfigDirty = true
        }
    }

    func setEdgeStripInnerColor(_ value: String?) {
        if let c = BayaanColorParser.parse(value) {
            config.innerStripColor = c
            visualConfigDirty = true
        }
    }

    func setPageWidth(_ value: Double) {
        let next = CGFloat(max(120, value))
        guard abs(next - config.pageWidth) > 0.25 else { return }
        config.pageWidth = next
        visualConfigDirty = true
    }

    func setPageOffsetX(_ value: Double) {
        let next = CGFloat(max(0, value))
        guard abs(next - config.pageOffsetX) > 0.25 else { return }
        config.pageOffsetX = next
        visualConfigDirty = true
    }

    func setContentWidth(_ value: Double) {
        let next = CGFloat(max(120, value))
        guard abs(next - config.contentWidth) > 0.25 else { return }
        config.contentWidth = next
        visualConfigDirty = true
    }

    func setContentHeight(_ value: Double) {
        let next = CGFloat(max(80, value))
        guard abs(next - config.contentHeight) > 0.25 else { return }
        config.contentHeight = next
        visualConfigDirty = true
    }

    func setBaseLineHeight(_ value: Double) {
        let next = CGFloat(max(16, value))
        guard abs(next - config.baseLineHeight) > 0.25 else { return }
        config.baseLineHeight = next
        visualConfigDirty = true
    }

    func setPaddingHorizontal(_ value: Double) {
        let next = CGFloat(max(0, value))
        guard abs(next - config.paddingHorizontal) > 0.25 else { return }
        config.paddingHorizontal = next
        visualConfigDirty = true
    }

    func setPaddingTop(_ value: Double) {
        let next = CGFloat(max(0, value))
        guard abs(next - config.paddingTop) > 0.25 else { return }
        config.paddingTop = next
        visualConfigDirty = true
    }

    func setSafeAreaTop(_ value: Double) {
        let next = CGFloat(max(0, value))
        guard abs(next - config.safeAreaTop) > 0.25 else { return }
        config.safeAreaTop = next
        visualConfigDirty = true
    }

    func setLabelTop(_ value: Double) {
        let next = CGFloat(value)
        guard abs(next - config.labelTop) > 0.25 else { return }
        config.labelTop = next
        visualConfigDirty = true
    }

    func setPageNumberBottom(_ value: Double) {
        let next = CGFloat(value)
        guard abs(next - config.pageNumberBottom) > 0.25 else { return }
        config.pageNumberBottom = next
        visualConfigDirty = true
    }

    func setPageLabelsJson(_ json: String?) {
        let next = json ?? ""
        guard next != lastPageLabelsJson else { return }
        lastPageLabelsJson = next
        guard !next.isEmpty,
              let data = next.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }
        surahLabels = (dict["surahs"] as? [String]) ?? []
        juzLabels = (dict["juzs"] as? [String]) ?? []
        pageLabels = (dict["pages"] as? [String]) ?? []
        visualConfigDirty = true
    }

    func setPageOverlaysJson(_ json: String?) {
        let next = json ?? ""
        guard next != lastPageOverlaysJson else { return }
        lastPageOverlaysJson = next
        guard !next.isEmpty,
              let data = next.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]]
        else {
            pageOverlays = [:]
            overlaysDirty = true
            return
        }
        var parsed: [Int: PagerPageOverlayData] = [:]
        parsed.reserveCapacity(raw.count)
        for (pageStr, pageDict) in raw {
            guard let pageNum = Int(pageStr) else { continue }
            var overlay = PagerPageOverlayData()
            if let rawColors = pageDict["c"] as? [String: [String: String]] {
                overlay.lineCharColors = BayaanMushafOverlayParser.parseLineCharColors(from: rawColors)
            }
            if let rawHighlights = pageDict["h"] as? [String: [[String: Any]]] {
                overlay.lineHighlights = BayaanMushafOverlayParser.parseLineHighlights(from: rawHighlights)
            }
            parsed[pageNum] = overlay
        }
        pageOverlays = parsed
        overlaysDirty = true
    }
}
