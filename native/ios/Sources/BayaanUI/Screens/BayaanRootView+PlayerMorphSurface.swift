import BayaanCoreModels
import SwiftUI

// MARK: - Full-Screen Capsule Morph Surface (`develop-ref/components/player/v2/PlayerSurface/index.tsx` 1:1)

struct BayaanSafeTopKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

struct BayaanMiniPlayerAnchorKey: PreferenceKey {
    static let defaultValue: CGRect? = nil

    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        if let next = nextValue(), next.width > 20, next.height > 20 {
            value = next
        }
    }
}

extension View {
    /// Keeps bottom chrome in place under the keyboard. The full-height frame matters: only a view
    /// that reaches the keyboard's safe area can ignore it.
    func pinnedBehindKeyboard() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    func measureMiniPlayerAnchor() -> some View {
        background(
            GeometryReader { geo in
                Color.clear
                    .preference(key: BayaanMiniPlayerAnchorKey.self, value: geo.frame(in: .global))
            }
        )
    }
}

struct BayaanPlayerMorphOverlayHost<Content: View>: View {
    @Environment(\.scenePhase) private var scenePhase
    let morphState: BayaanRootView.PlayerMorphState
    let isInteractiveOpen: Bool
    let originRectProvider: () -> CGRect?
    let reduceMotion: Bool
    let backgroundColor: Color
    let language: LanguageCode
    let content: (_ fullSize: CGSize, _ openOnQueue: Bool) -> Content

    var body: some View {
        if morphState.isSurfaceMounted {
            GeometryReader { fullProxy in
                let fullSize = fullProxy.size
                let fullOrigin = fullProxy.frame(in: .global).origin
                let localOriginRect = originRectProvider().map { r in
                    CGRect(
                        x: r.minX - fullOrigin.x,
                        y: r.minY - fullOrigin.y,
                        width: r.width,
                        height: r.height
                    )
                }
                let isTabletWide = BayaanTabletSidebarMetrics.isTabletShell(windowSize: fullSize)

                BayaanPlayerMorphSurface(
                    progress: morphState.progress,
                    originRect: localOriginRect,
                    fullSize: fullSize,
                    isTablet: isTabletWide,
                    reduceMotion: reduceMotion,
                    backgroundColor: backgroundColor,
                    language: language,
                    isInteractiveOpen: isInteractiveOpen
                ) {
                    content(fullSize, morphState.openOnQueue)
                        .id(morphState.generation)
                        .environment(\.bayaanPlayerIsParked, morphState.isParked)
                        .environment(\.bayaanPageIsUnseen, morphState.isParked || scenePhase == .background)
                        // From the start of the closing on. The UI tests still list the controls of a parked
                        // player; whether VoiceOver reaches them has to be tried on a phone.
                        .accessibilityHidden(!isInteractiveOpen)
                }
            }
            .ignoresSafeArea()
            .zIndex(2000)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("bayaan_full_player_surface")
            .opacity(morphState.isParked ? 0 : 1)
            .allowsHitTesting(!morphState.isParked)
            .accessibilityHidden(!isInteractiveOpen)
        }
    }
}

private struct BayaanPlayerMorphSurface<Content: View>: View {
    let progress: CGFloat
    let originRect: CGRect?
    let fullSize: CGSize
    let isTablet: Bool
    let reduceMotion: Bool
    let backgroundColor: Color
    let language: LanguageCode
    let isInteractiveOpen: Bool
    let content: () -> Content

    var body: some View {
        content()
            .modifier(
                BayaanPlayerMorphModifier(
                    progress: progress,
                    originRect: originRect,
                    fullSize: fullSize,
                    isTablet: isTablet,
                    reduceMotion: reduceMotion,
                    backgroundColor: backgroundColor,
                    language: language,
                    isInteractiveOpen: isInteractiveOpen
                )
            )
    }
}

private struct BayaanPlayerMorphModifier: ViewModifier, @MainActor Animatable {
    var progress: CGFloat
    let originRect: CGRect?
    let fullSize: CGSize
    let isTablet: Bool
    let reduceMotion: Bool
    let backgroundColor: Color
    let language: LanguageCode
    let isInteractiveOpen: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }

    private func clamp01(_ v: CGFloat) -> CGFloat {
        min(1.0, max(0.0, v))
    }

    func body(content: Content) -> some View {
        // Exact `overshootClamping: true` clamping (`PlayerSurface/index.tsx:47-52`)
        let p = clamp01(progress)
        let isSettledOpen = p >= 0.99 || (isInteractiveOpen && p >= 0.98)
        let w = max(1, fullSize.width)
        let h = max(1, fullSize.height)
        let screenCornerRadius: CGFloat = 44.0
        let fallback = CGRect(x: 0, y: h, width: w, height: h)
        let o = originRect ?? fallback
        let originRadius: CGFloat = isTablet
            ? 14.0
            : (originRect != nil ? (o.height / 2.0) : screenCornerRadius)

        let frameW = (reduceMotion || isSettledOpen) ? w : lerp(o.width, w, p)
        let frameH = (reduceMotion || isSettledOpen) ? h : lerp(o.height, h, p)
        let frameX = (reduceMotion || isSettledOpen) ? 0 : lerp(o.minX, 0, p)
        let frameY = (reduceMotion || isSettledOpen) ? 0 : lerp(o.minY, 0, p)

        // Corner radius `[0, 0.9, 1] -> [origin.radius, 44, 0]` (`PlayerSurface/index.tsx:302-306`)
        let cornerRadius: CGFloat = {
            if reduceMotion || isSettledOpen { return 0 }
            if p <= 0.9 {
                return lerp(originRadius, screenCornerRadius, p / 0.9)
            }
            return lerp(screenCornerRadius, 0, (p - 0.9) / 0.1)
        }()

        // Content uniform scale `[0, 1] -> [origin.width / w, 1]` & opacity `[0.1, 0.45] -> [0, 1]`
        let startScale: CGFloat = (reduceMotion || originRect == nil) ? 1.0 : max(0.2, o.width / w)
        let contentScale = isSettledOpen ? 1.0 : lerp(startScale, 1.0, p)
        let contentOpacity = isSettledOpen
            ? 1.0
            : (reduceMotion ? Double(p) : Double(clamp01((p - 0.10) / 0.35)))

        // Seamless opaque surface crossfade (ZERO mid-spring `.regularMaterial` shader compilation hitch).
        let bgOpacity = isSettledOpen
            ? 1.0
            : (reduceMotion ? Double(p) : Double(clamp01(0.18 + p * 0.82)))
        let backdropOpacity = Double(p) * 0.50

        ZStack(alignment: .topLeading) {
            Color.black
                .opacity(backdropOpacity)
                .frame(width: w, height: h)
                .allowsHitTesting(false)

            // Morphing container clipped via pure `layer.cornerRadius` + `masksToBounds` (NOT `.mask`,
            // which creates an offscreen alpha-mask pass that dulls iOS 26 `UIGlassEffect` specular lensing).
            // `content` ALWAYS lays out at full `(w, h)` so FullPlayerView geometry & hit targets remain 1:1.
            ZStack(alignment: .topLeading) {
                if !isSettledOpen {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(backgroundColor)
                        .opacity(bgOpacity)
                        .allowsHitTesting(false)
                }

                content
                    .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
                    .frame(width: w, height: h, alignment: .topLeading)
                    .scaleEffect(contentScale, anchor: .topLeading)
                    .opacity(contentOpacity)
            }
            .frame(width: frameW, height: frameH, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .offset(x: frameX, y: frameY)
            .allowsHitTesting(isInteractiveOpen)
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .environment(\.layoutDirection, .leftToRight)
    }
}
