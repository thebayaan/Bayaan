import SwiftUI

#if os(iOS)
import UIKit
#endif

/// Subtle tactile spring press style (`scaleTo = 0.97`, `homeKit.tsx`).
public struct BayaanPressScaleStyle: ButtonStyle {
    public let scaleTo: CGFloat

    public init(scaleTo: CGFloat = 0.97) {
        self.scaleTo = scaleTo
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scaleTo : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

#if os(iOS) && compiler(>=6.2)
@available(iOS 26.0, *)
@MainActor
private final class WeakGlassDisplayLinkProxy: NSObject {
    private weak var owner: BayaanUIKitGlassContainerView?

    init(_ owner: BayaanUIKitGlassContainerView) {
        self.owner = owner
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let owner else {
            link.invalidate()
            return
        }
        owner.onVisibilityTick()
    }
}

/// Native UIKit iOS 26 Liquid Glass container view mirroring `expo-glass-effect/ios/GlassView.swift` 1:1:
/// - Installs `UIGlassEffect(style: .regular)` inside `layoutSubviews()` ONLY once attached to a window,
///   laid out with non-zero bounds, and visible (`effectiveAlpha > 0.02`), preventing iOS 26 from
///   silently skipping specular refraction & rim highlights when initialized off-screen or at `opacity == 0`.
/// - Performs clean `UIVisualEffect()` teardown before re-installing on `willMove(toWindow: nil)`,
///   `isInteractive` toggle, or post-morph 1:1 scale settle so animated FullPlayer headers/controls
///   and floating MiniPlayer capsules always preserve luminous iOS 26 Liquid Glass refraction.
@available(iOS 26.0, *)
@MainActor
private final class BayaanUIKitGlassContainerView: UIView {
    private let glassEffectView = UIVisualEffectView()
    private var isEffectInstalled: Bool = false
    private var installedWhileScaled: Bool = false
    private var scaleSettleTicks: Int = 0
    private var visibilityLink: CADisplayLink?

    private var currentCornerRadius: CGFloat?
    private var currentInteractive: Bool = true
    private var currentDarkMode: Bool = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true

        glassEffectView.backgroundColor = .clear
        glassEffectView.isOpaque = false
        glassEffectView.isUserInteractionEnabled = false
        glassEffectView.isAccessibilityElement = false
        glassEffectView.accessibilityElementsHidden = true
        glassEffectView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        glassEffectView.frame = bounds
        addSubview(glassEffectView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(cornerRadius: CGFloat?, interactive: Bool, isDarkMode: Bool) {
        let radiusChanged = currentCornerRadius != cornerRadius
        let interactiveChanged = currentInteractive != interactive
        let darkModeChanged = currentDarkMode != isDarkMode

        currentCornerRadius = cornerRadius
        currentInteractive = interactive
        currentDarkMode = isDarkMode

        let targetStyle: UIUserInterfaceStyle = isDarkMode ? .dark : .light
        if glassEffectView.overrideUserInterfaceStyle != targetStyle {
            glassEffectView.overrideUserInterfaceStyle = targetStyle
        }

        if isEffectInstalled {
            if interactiveChanged {
                installEffect()
            } else if darkModeChanged {
                if let existing = glassEffectView.effect as? UIGlassEffect {
                    glassEffectView.effect = existing
                } else {
                    installEffect()
                }
            }
            if radiusChanged {
                applyCorners()
            }
        } else {
            applyCorners()
            setNeedsLayout()
        }
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            stopVisibilityLink()
            glassEffectView.effect = UIVisualEffect()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            isEffectInstalled = false
            installedWhileScaled = false
            scaleSettleTicks = 0
            stopVisibilityLink()
        } else {
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if glassEffectView.frame != bounds {
            glassEffectView.frame = bounds
        }
        applyCorners()

        guard !isEffectInstalled else { return }
        guard window != nil, bounds.width > 1, bounds.height > 1 else {
            if window != nil {
                startVisibilityLink()
            }
            return
        }

        let alpha = effectiveAlpha
        if alpha > 0.02 {
            installEffect()
            let scale = effectiveWindowScale
            if scale < 0.985 || alpha < 0.98 {
                installedWhileScaled = true
                scaleSettleTicks = 0
                startVisibilityLink()
            } else {
                installedWhileScaled = false
                scaleSettleTicks = 0
                stopVisibilityLink()
            }
        } else {
            startVisibilityLink()
        }
    }

    private var effectiveAlpha: CGFloat {
        guard window != nil else { return 0 }
        var opacity: CGFloat = 1
        var cursor: UIView? = self
        while let current = cursor {
            if current.isHidden {
                return 0
            }
            opacity *= current.alpha
            cursor = current.superview
        }
        return opacity
    }

    private var effectiveWindowScale: CGFloat {
        guard let window, bounds.width > 1 else { return 1 }
        let projected = convert(bounds, to: window)
        return projected.width / bounds.width
    }

    private func installEffect() {
        isEffectInstalled = true
        glassEffectView.overrideUserInterfaceStyle = currentDarkMode ? .dark : .light
        glassEffectView.effect = UIVisualEffect()
        let effect = UIGlassEffect(style: .regular)
        effect.isInteractive = currentInteractive
        glassEffectView.effect = effect
        applyCorners()
    }

    private func applyCorners() {
        if let cornerRadius = currentCornerRadius {
            glassEffectView.cornerConfiguration = .corners(radius: .fixed(Double(cornerRadius)))
        } else {
            glassEffectView.cornerConfiguration = .capsule()
        }
        glassEffectView.layer.cornerCurve = .continuous
    }

    private func startVisibilityLink() {
        guard visibilityLink == nil else { return }
        let proxy = WeakGlassDisplayLinkProxy(self)
        let link = CADisplayLink(target: proxy, selector: #selector(WeakGlassDisplayLinkProxy.tick(_:)))
        link.add(to: .main, forMode: .common)
        visibilityLink = link
    }

    private func stopVisibilityLink() {
        visibilityLink?.invalidate()
        visibilityLink = nil
    }

    func onVisibilityTick() {
        guard window != nil else {
            stopVisibilityLink()
            return
        }
        if !isEffectInstalled {
            if bounds.width > 1, bounds.height > 1, effectiveAlpha > 0.02 {
                setNeedsLayout()
            }
        } else if installedWhileScaled {
            scaleSettleTicks += 1
            if bounds.width > 1, bounds.height > 1, effectiveAlpha >= 0.99, effectiveWindowScale >= 0.99 {
                installedWhileScaled = false
                scaleSettleTicks = 0
                stopVisibilityLink()
                installEffect()
            } else if scaleSettleTicks >= 90 {
                installedWhileScaled = false
                scaleSettleTicks = 0
                stopVisibilityLink()
            }
        } else {
            stopVisibilityLink()
        }
    }
}

/// Native UIKit iOS 26 Liquid Glass backdrop (`UIVisualEffectView(effect: UIGlassEffect(style: .regular))`)
/// matching `expo-glass-effect`'s `GlassView` 1:1.
@available(iOS 26.0, *)
private struct BayaanUIKitGlassBackdrop: UIViewRepresentable {
    let cornerRadius: CGFloat?
    let interactive: Bool
    let isDarkMode: Bool

    func makeUIView(context: Context) -> BayaanUIKitGlassContainerView {
        let view = BayaanUIKitGlassContainerView()
        view.configure(cornerRadius: cornerRadius, interactive: interactive, isDarkMode: isDarkMode)
        return view
    }

    func updateUIView(_ uiView: BayaanUIKitGlassContainerView, context: Context) {
        uiView.configure(cornerRadius: cornerRadius, interactive: interactive, isDarkMode: isDarkMode)
    }
}
#endif

/// Official iOS 26 Liquid Glass surface modifier (`UIGlassEffect` matching `expo-glass-effect`)
/// with clean frosted fallback on iOS 17–18 and macOS.
public struct BayaanGlassSurfaceModifier<S: Shape>: ViewModifier {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.displayScale) private var displayScale
    public let shape: S
    public let interactive: Bool
    public let showBorder: Bool

    public init(shape: S, interactive: Bool = true, showBorder: Bool = true) {
        self.shape = shape
        self.interactive = interactive
        self.showBorder = showBorder
    }

    private var resolvedCornerRadius: CGFloat? {
        if let rounded = shape as? RoundedRectangle {
            return rounded.cornerSize.width
        }
        return nil
    }

    public func body(content: Content) -> some View {
        #if os(iOS) && compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let hairline = 1.0 / max(1.0, displayScale)
            content
                .background {
                    BayaanUIKitGlassBackdrop(
                        cornerRadius: resolvedCornerRadius,
                        interactive: interactive,
                        isDarkMode: theme.isDarkMode
                    )
                    .allowsHitTesting(false)
                }
                .overlay {
                    if showBorder {
                        shape
                            .stroke(theme.text.opacity(0.10), lineWidth: hairline)
                            .allowsHitTesting(false)
                    }
                }
        } else {
            fallbackSurface(content)
        }
        #else
        fallbackSurface(content)
        #endif
    }

    @ViewBuilder
    private func fallbackSurface(_ content: Content) -> some View {
        content
            .background {
                shape
                    .fill(.ultraThinMaterial)
                    .overlay {
                        shape.fill(
                            theme.isDarkMode
                                ? Color.white.opacity(0.08)
                                : Color.white.opacity(0.58)
                        )
                    }
            }
            .clipShape(shape)
            .overlay {
                if showBorder {
                    shape.stroke(
                        theme.isDarkMode
                            ? Color.white.opacity(0.14)
                            : Color.black.opacity(0.08),
                        lineWidth: 0.5
                    )
                }
            }
    }
}

public extension View {
    func bayaanGlassSurface<S: Shape>(
        in shape: S,
        interactive: Bool = true,
        showBorder: Bool = true
    ) -> some View {
        modifier(BayaanGlassSurfaceModifier(shape: shape, interactive: interactive, showBorder: showBorder))
    }
}

/// Floating glass pill / circular icon button (`@ms(44)` player controls, settings button, etc.).
public struct GlassPillButton<Content: View>: View {
    @Environment(\.bayaanTheme) private var theme

    public let size: CGFloat?
    public let horizontalPadding: CGFloat
    public let interactive: Bool
    public let showBorder: Bool
    public let action: () -> Void
    public let content: () -> Content

    public init(
        size: CGFloat? = BayaanLayoutMetrics.playerPillButtonSize,
        horizontalPadding: CGFloat = 0,
        interactive: Bool = true,
        showBorder: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.size = size
        self.horizontalPadding = horizontalPadding
        self.interactive = interactive
        self.showBorder = showBorder
        self.action = action
        self.content = content
    }

    public var body: some View {
        Button(action: action) {
            content()
                .frame(width: size, height: size)
                .padding(.horizontal, horizontalPadding)
                .background(Color.black.opacity(0.001), in: Capsule(style: .continuous))
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.94))
        .bayaanGlassSurface(
            in: Capsule(style: .continuous),
            interactive: interactive,
            showBorder: showBorder
        )
    }
}
