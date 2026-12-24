import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - In-Hierarchy Player Sheet Dismiss Environment & Flush Container

private struct PlayerSheetDismissActionKey: EnvironmentKey {
    static let defaultValue: (@MainActor @Sendable () -> Void)? = nil
}

internal extension EnvironmentValues {
    var playerSheetDismissAction: (@MainActor @Sendable () -> Void)? {
        get { self[PlayerSheetDismissActionKey.self] }
        set { self[PlayerSheetDismissActionKey.self] = newValue }
    }
}

private struct PlayerFlushSheetContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 {
            value = next
        }
    }
}

/// Flush edge-to-edge M4 action sheet container wrapping `BayaanActionSheetContainer`
/// (`AdaptiveActionSheet.tsx` 1:1):
/// - **iPhone**: edge-to-edge full width, flush bottom (ZERO iOS 26 floating inset margins or bottom gap),
///   top-only `@ms(20)` continuous corners, `0.5pt` top/side hairline border, `@ms(40) x 2.5pt` drag handle,
///   exact `@ms(18)` bold header + optional `@ms(13)` subtitle + `1pt` `alpha(0.06)` divider, and
///   single-identity intrinsic-height-bounded scroll container (never identity-swapping `ViewThatFits`)
///   or explicit `fixedHeightFraction` for scrollable sheets.
/// - **iPad**: centered `560×760` rounded-20 modal card (`BayaanActionSheetContainer.tabletBody`).
internal struct PlayerFlushActionSheet<Content: View>: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.playerSheetDismissAction) private var sheetDismissAction

    @State private var measuredContentHeight: CGFloat = 0

    let title: String
    let subtitle: String?
    let headerVerticalPadding: CGFloat?
    let fixedHeightFraction: CGFloat?
    let usesScrollFallback: Bool
    let scrollAccessibilityIdentifier: String?
    let content: () -> Content

    init(
        title: String,
        subtitle: String? = nil,
        headerVerticalPadding: CGFloat? = nil,
        fixedHeightFraction: CGFloat? = nil,
        usesScrollFallback: Bool = true,
        scrollAccessibilityIdentifier: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.headerVerticalPadding = headerVerticalPadding
        self.fixedHeightFraction = fixedHeightFraction
        self.usesScrollFallback = usesScrollFallback
        self.scrollAccessibilityIdentifier = scrollAccessibilityIdentifier
        self.content = content
    }

    @MainActor
    private static var windowBottomSafeInset: CGFloat {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom != .pad else { return 0 }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.flatMap(\.windows).first
        return window?.safeAreaInsets.bottom ?? 0
        #else
        return 0
        #endif
    }

    var body: some View {
        let headerPadV = headerVerticalPadding ?? BayaanScale.ms(14)
        // When hosted inside FullPlayerView's `.ignoresSafeArea()` in-hierarchy overlay,
        // `BayaanActionSheetContainer`'s `proxy.safeAreaInsets.bottom` is 0, so reserve the true
        // home-indicator bottom safe inset here matching `react-native-actions-sheet`'s
        // `useBottomSafeAreaPadding = true`.
        let extraBottomSafe: CGFloat = sheetDismissAction != nil ? Self.windowBottomSafeInset : 0

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            fixedHeightFraction: fixedHeightFraction,
            onDismiss: sheetDismissAction.map { action in
                { MainActor.assumeIsolated { action() } }
            },
            isInHierarchy: sheetDismissAction != nil
        ) {
            VStack(spacing: 0) {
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
                .padding(.vertical, headerPadV)
                .padding(.horizontal, BayaanScale.ms(20))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(theme.text.opacity(0.06))
                        .frame(height: 1)
                }

                if fixedHeightFraction == nil && usesScrollFallback {
                    intrinsicScrollWrapper
                } else {
                    content()
                }

                if extraBottomSafe > 0 {
                    Color.clear
                        .frame(height: extraBottomSafe)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    @ViewBuilder
    private var intrinsicScrollWrapper: some View {
        let scroll = ScrollView(.vertical, showsIndicators: false) {
            content()
                .background(
                    GeometryReader { contentProxy in
                        Color.clear
                            .preference(
                                key: PlayerFlushSheetContentHeightKey.self,
                                value: contentProxy.size.height
                            )
                    }
                )
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(
            idealHeight: measuredContentHeight > 0 ? measuredContentHeight : nil,
            maxHeight: measuredContentHeight > 0 ? measuredContentHeight : nil
        )
        .onPreferenceChange(PlayerFlushSheetContentHeightKey.self) { height in
            if height > 0 && abs(height - measuredContentHeight) > 0.5 {
                measuredContentHeight = height
            }
        }

        if let scrollAccessibilityIdentifier {
            scroll.accessibilityIdentifier(scrollAccessibilityIdentifier)
        } else {
            scroll
        }
    }
}

/// Single-sound Ambient Sounds Sheet matching `develop-ref/components/sheets/AmbientSoundsPanel.tsx:50-560`
/// and `VISUAL_SPEC_M2_M3_M4.json:1481-1522`:
/// - Strictly single active sound selection (`None` + 7 nature sounds `rain..wind`).
/// - 2×4 sound tile grid on phone (`3` columns inside iPad popover).
/// - Directly below the grid (when enabled, NO card wrapper): `"Volume"` (`@ms(15)` SemiBold),
///   percentage (`@ms(14)` Medium `alpha 0.60`), and ONE forced-LTR native `Slider` (`0..1`, `step 0.05`,
///   tint `theme.text`, height `@ms(40)`).
/// - ZERO Presets, ZERO Turn Off All, ZERO Pause with Recitation toggle, ZERO Track Mix sliders.
public struct AmbientMixerSheet: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let mixer: AmbientSoundsMixer
    public let isMainActivelyPlaying: (() -> Bool)?

    public init(
        mixer: AmbientSoundsMixer,
        isMainActivelyPlaying: (() -> Bool)? = nil
    ) {
        self.mixer = mixer
        self.isMainActivelyPlaying = isMainActivelyPlaying
    }

    public var body: some View {
        PlayerFlushActionSheet(
            title: BayaanPlayerStudyL10n.t(
                "sheets:ambient.title",
                engine: mixer.localizationEngine,
                language: language,
                en: "Ambient Sounds",
                ar: "الأصوات المحيطة"
            ),
            headerVerticalPadding: BayaanScale.ms(16) + 0.65,
            fixedHeightFraction: nil,
            usesScrollFallback: true,
            scrollAccessibilityIdentifier: "ambient_mixer_scroll"
        ) {
            AmbientMixerPanelContent(
                mixer: mixer,
                isPopoverLayout: false,
                isMainActivelyPlaying: isMainActivelyPlaying
            )
        }
        .onDisappear {
            if let isMainActivelyPlaying {
                mixer.stopSamplingIfMainIdle(isMainActivelyPlaying: isMainActivelyPlaying())
            }
        }
    }
}

/// Reusable Ambient Sounds panel rendered inside `AmbientMixerSheet` (phone sheet)
/// or inside an iPad `.popover` (`AmbientPopover` in `TabletPlayerLayout`, `width = 380pt`).
public struct AmbientMixerPanelContent: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    public let mixer: AmbientSoundsMixer
    public let isPopoverLayout: Bool
    public let isMainActivelyPlaying: (() -> Bool)?

    @State private var popoverContentHeight: CGFloat?

    public init(
        mixer: AmbientSoundsMixer,
        isPopoverLayout: Bool = false,
        isMainActivelyPlaying: (() -> Bool)? = nil
    ) {
        self.mixer = mixer
        self.isPopoverLayout = isPopoverLayout
        self.isMainActivelyPlaying = isMainActivelyPlaying
    }

    private var gridColumnCount: Int {
        isPopoverLayout ? 3 : 2
    }

    private var activeSound: AmbientSoundTrack? {
        mixer.selectedTrack
    }

    /// Enforces strictly single active ambient sound matching `AmbientSoundsPanel.tsx:63-68`,
    /// mirroring actual `masterVolume` to Rust and persisting to `UserDb`.
    private func selectSingleTrack(_ track: AmbientSoundTrack) {
        mixer.selectSingleTrack(track)
    }

    public var body: some View {
        // `AmbientSoundsPanel.tsx:475-492`: 2-col phone grid (`width: 47%` + `space-between` => ~@ms(20) col gap,
        // `gap: @ms(12)` row gap); 3-col unscaled iPad popover grid (`gap: 8`).
        let colGap: CGFloat = isPopoverLayout ? 8 : BayaanScale.ms(20)
        let rowGap: CGFloat = isPopoverLayout ? 8 : BayaanScale.ms(12)
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: colGap),
            count: gridColumnCount
        )
        let isEnabled = activeSound != nil
        let engineRef = mixer.localizationEngine
        let ambientTitle = BayaanPlayerStudyL10n.t(
            "sheets:ambient.title",
            engine: engineRef,
            language: language,
            en: "Ambient Sounds",
            ar: "الأصوات المحيطة"
        )
        let noneTitle = BayaanPlayerStudyL10n.t(
            "sheets:ambient.none",
            engine: engineRef,
            language: language,
            en: "None",
            ar: "بلا صوت"
        )
        let volumeTitle = BayaanPlayerStudyL10n.t(
            "sheets:ambient.volume",
            engine: engineRef,
            language: language,
            en: "Volume",
            ar: "مستوى الصوت"
        )
        let volumePercent = BayaanPlayerStudyL10n.percent(
            Int((mixer.masterVolume * 100).rounded()),
            engine: engineRef,
            language: language
        )

        let panelBody = VStack(alignment: .leading, spacing: 0) {
            if isPopoverLayout {
                Text(ambientTitle)
                    .font(BayaanFont.ui(size: 18, weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(theme.text.opacity(0.06))
                            .frame(height: 1)
                    }
            }

            VStack(alignment: .leading, spacing: 0) {
                // Grid matching `AmbientSoundsPanel.tsx`: None + exact 7 tracks (`rain..wind`)
                LazyVGrid(columns: columns, spacing: rowGap) {
                    ambientCard(
                        title: noneTitle,
                        selected: !isEnabled,
                        identifier: "ambient_tile_none",
                        icon: { AmbientTrackArtView(track: nil, color: theme.text) }
                    ) {
                        BayaanAnalytics.track(.ambientToggled(soundType: mixer.preferredTrack?.rawValue, enabled: false))
                        mixer.stopAll()
                    }

                    ForEach(AmbientSoundTrack.allCases) { track in
                        let selected = activeSound == track
                        ambientCard(
                            title: track.localizedDisplayName(language: language, engine: engineRef),
                            selected: selected,
                            identifier: "ambient_tile_\(track.rawValue)",
                            icon: { AmbientTrackArtView(track: track, color: theme.text) }
                        ) {
                            selectSingleTrack(track)
                        }
                    }
                }

                // Single Volume Slider directly below the grid (NO card wrapper) — `AmbientSoundsPanel.tsx:147-165, 537-559`
                if isEnabled {
                    VStack(alignment: .leading, spacing: isPopoverLayout ? 8 : BayaanScale.ms(8)) {
                        HStack {
                            Text(volumeTitle)
                                .font(BayaanFont.ui(
                                    size: isPopoverLayout ? 15 : BayaanScale.ms(15),
                                    weight: .semibold,
                                    language: language
                                ))
                                .foregroundStyle(theme.text)
                            Spacer()
                            Text(volumePercent)
                                .font(BayaanFont.ui(
                                    size: isPopoverLayout ? 14 : BayaanScale.ms(14),
                                    weight: .medium,
                                    language: language
                                ))
                                .foregroundStyle(theme.text.opacity(0.60))
                                .monospacedDigit()
                        }

                        Slider(
                            value: Binding(
                                get: { Double(mixer.masterVolume) },
                                set: { mixer.setMasterVolume(Float($0)) }
                            ),
                            in: 0...1,
                            step: 0.05
                        )
                        .tint(theme.text)
                        // Match UIKit `UISlider` intrinsic height (`31pt`) rather than inflating dead space above/below track
                        // (`[R4-02]`: aligns sheet top `y ≈ 498px` clearing Verse `1:1` and Volume slider `cy ≈ 2344px`).
                        .frame(height: isPopoverLayout ? 32 : 31)
                        .environment(\.layoutDirection, .leftToRight)
                        .accessibilityLabel(volumeTitle)
                        .accessibilityIdentifier("ambient_master_volume_slider")
                    }
                    .padding(.top, isPopoverLayout ? 24 : BayaanScale.ms(24))
                }
            }
            .padding(.horizontal, isPopoverLayout ? 16 : BayaanScale.ms(20))
            .padding(.top, isPopoverLayout ? 16 : BayaanScale.ms(20))
            .padding(.bottom, isPopoverLayout ? 12 : BayaanScale.ms(40))
        }

        Group {
            if isPopoverLayout {
                // As tall as its content; scrolls only when the window is too short.
                ScrollView(showsIndicators: false) {
                    panelBody
                        .onGeometryChange(for: CGFloat.self) { geo in
                            geo.size.height
                        } action: { newHeight in
                            popoverContentHeight = newHeight
                        }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(idealHeight: popoverContentHeight, maxHeight: popoverContentHeight)
                .accessibilityIdentifier("ambient_mixer_scroll")
            } else {
                panelBody
            }
        }
    }

    private func ambientCard<Icon: View>(
        title: String,
        selected: Bool,
        identifier: String,
        @ViewBuilder icon: () -> Icon,
        action: @escaping () -> Void
    ) -> some View {
        let iconSize: CGFloat = isPopoverLayout ? 34 : BayaanScale.ms(34)
        let cardGap: CGFloat = isPopoverLayout ? 6 : BayaanScale.ms(6)
        let cardPadV: CGFloat = isPopoverLayout ? 14 : (BayaanScale.ms(16) + 0.75)
        let cardPadH: CGFloat = isPopoverLayout ? 6 : BayaanScale.ms(12)
        let cardRadius: CGFloat = isPopoverLayout ? 14 : BayaanScale.ms(16)
        let labelSize: CGFloat = isPopoverLayout ? 13 : BayaanScale.ms(14)

        return Button(action: action) {
            VStack(spacing: cardGap) {
                icon()
                    .frame(width: iconSize, height: iconSize)
                Text(title)
                    .font(BayaanFont.ui(size: labelSize, weight: selected ? .bold : .semibold, language: language))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, cardPadV)
            .padding(.horizontal, cardPadH)
            .background(
                selected ? theme.text.opacity(0.12) : theme.text.opacity(0.04),
                in: RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                    .strokeBorder(
                        selected ? theme.text.opacity(0.30) : theme.text.opacity(0.06),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(BayaanPressScaleStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}

/// Custom 40×40 vector artwork matching `AmbientSoundsPanel.tsx:197-440` 1:1.
public struct AmbientTrackArtView: View {
    public let track: AmbientSoundTrack?
    public let color: Color

    public init(track: AmbientSoundTrack?, color: Color) {
        self.track = track
        self.color = color
    }

    public var body: some View {
        Canvas { context, size in
            let s = min(size.width, size.height) / 40.0
            let fill = color.opacity(0.12)
            let fillDeep = color.opacity(0.25)

            switch track {
            case .none:
                let circle = Path(ellipseIn: CGRect(x: 6 * s, y: 6 * s, width: 28 * s, height: 28 * s))
                context.stroke(circle, with: .color(color.opacity(0.4)), lineWidth: 1.5 * s)
                var slash = Path()
                slash.move(to: CGPoint(x: 10 * s, y: 10 * s))
                slash.addLine(to: CGPoint(x: 30 * s, y: 30 * s))
                context.stroke(slash, with: .color(color.opacity(0.4)), style: StrokeStyle(lineWidth: 1.5 * s, lineCap: .round))

            case .rain:
                let streaks: [(CGFloat, CGFloat, CGFloat, Color)] = [
                    (12, 6, 24, fill), (20, 4, 28, fillDeep), (28, 8, 22, fill),
                ]
                for (x, y1, y2, c) in streaks {
                    var p = Path()
                    p.move(to: CGPoint(x: x * s, y: y1 * s))
                    p.addLine(to: CGPoint(x: x * s, y: y2 * s))
                    context.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: 4 * s, lineCap: .round))
                }
                for (x, y) in [(12, 30), (20, 34), (28, 28)] as [(CGFloat, CGFloat)] {
                    context.fill(Path(ellipseIn: CGRect(x: (x - 3) * s, y: (y - 3) * s, width: 6 * s, height: 6 * s)), with: .color(color))
                }

            case .forest:
                let bars: [(CGFloat, CGFloat, CGFloat, CGFloat, Color)] = [
                    (4, 12, 5, 24, fill),
                    (12, 6, 5, 30, fillDeep),
                    (20, 10, 5, 26, color.opacity(0.7)),
                    (28, 14, 5, 22, fill),
                    (35, 18, 3, 18, fillDeep.opacity(0.5)),
                ]
                for (x, y, w, h, c) in bars {
                    let rect = RoundedRectangle(cornerRadius: (w / 2) * s).path(in: CGRect(x: x * s, y: y * s, width: w * s, height: h * s))
                    context.fill(rect, with: .color(c))
                }

            case .ocean:
                for (r, yBase, c) in [(14, 30, fill), (10, 32, fillDeep), (6, 34, color.opacity(0.5))] as [(CGFloat, CGFloat, Color)] {
                    var arc = Path()
                    arc.addArc(center: CGPoint(x: 20 * s, y: yBase * s), radius: r * s, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                    arc.closeSubpath()
                    context.fill(arc, with: .color(c))
                }
                // Outer sun circle `cx="20" cy="12" r="5"`
                context.stroke(Path(ellipseIn: CGRect(x: 15 * s, y: 7 * s, width: 10 * s, height: 10 * s)), with: .color(color), lineWidth: 1.5 * s)
                // Inner sun fill arc `M17.5 12a2.5 2.5 0 015 0` (`AmbientSoundsPanel.tsx:294`)
                var sunArc = Path()
                sunArc.addArc(center: CGPoint(x: 20 * s, y: 12 * s), radius: 2.5 * s, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                sunArc.closeSubpath()
                context.fill(sunArc, with: .color(fill))

            case .stream:
                // Exact SVG `M{xOff} 4 c12 4 12 12 0 16 s0 12 12 16`:
                // Reflected `s` control1 = (xOff - 12, 24), control2 = (xOff, 32), end = (xOff + 12, 36)
                for (xOff, w, c) in [(8, 6, fillDeep), (20, 6, fill), (14, 2, color.opacity(0.6))] as [(CGFloat, CGFloat, Color)] {
                    var p = Path()
                    p.move(to: CGPoint(x: xOff * s, y: 4 * s))
                    p.addCurve(
                        to: CGPoint(x: xOff * s, y: 20 * s),
                        control1: CGPoint(x: (xOff + 12) * s, y: 8 * s),
                        control2: CGPoint(x: (xOff + 12) * s, y: 16 * s)
                    )
                    p.addCurve(
                        to: CGPoint(x: (xOff + 12) * s, y: 36 * s),
                        control1: CGPoint(x: (xOff - 12) * s, y: 24 * s),
                        control2: CGPoint(x: xOff * s, y: 32 * s)
                    )
                    context.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: w * s, lineCap: .round))
                }

            case .thunder:
                var bolt = Path()
                bolt.move(to: CGPoint(x: 20 * s, y: 2 * s))
                bolt.addLine(to: CGPoint(x: 24 * s, y: 16 * s))
                bolt.addLine(to: CGPoint(x: 32 * s, y: 16 * s))
                bolt.addLine(to: CGPoint(x: 18 * s, y: 26 * s))
                bolt.addLine(to: CGPoint(x: 22 * s, y: 38 * s))
                bolt.addLine(to: CGPoint(x: 8 * s, y: 22 * s))
                bolt.addLine(to: CGPoint(x: 16 * s, y: 22 * s))
                bolt.closeSubpath()
                context.fill(bolt, with: .color(color.opacity(0.7)))

                // 3 diagonal spark lines (`AmbientSoundsPanel.tsx:329-358`)
                let sparks: [(CGFloat, CGFloat, CGFloat, CGFloat, Double)] = [
                    (30, 6, 34, 4, 0.4),
                    (32, 12, 37, 11, 0.3),
                    (6, 28, 2, 30, 0.3),
                ]
                for (x1, y1, x2, y2, alpha) in sparks {
                    var sp = Path()
                    sp.move(to: CGPoint(x: x1 * s, y: y1 * s))
                    sp.addLine(to: CGPoint(x: x2 * s, y: y2 * s))
                    context.stroke(sp, with: .color(color.opacity(alpha)), style: StrokeStyle(lineWidth: 1.5 * s, lineCap: .round))
                }

            case .fireplace:
                let flames: [(CGFloat, CGFloat, CGFloat, Color)] = [
                    (20, 2, 8, fill),
                    (20, 8, 5, fillDeep),
                    (20, 14, 3, color.opacity(0.5)),
                ]
                for (cx, topY, halfW, c) in flames {
                    var tri = Path()
                    tri.move(to: CGPoint(x: cx * s, y: topY * s))
                    tri.addLine(to: CGPoint(x: (cx + halfW) * s, y: 22 * s))
                    tri.addLine(to: CGPoint(x: (cx - halfW) * s, y: 22 * s))
                    tri.closeSubpath()
                    context.fill(tri, with: .color(c))
                }
                context.fill(RoundedRectangle(cornerRadius: 2 * s).path(in: CGRect(x: 10 * s, y: 26 * s, width: 20 * s, height: 4 * s)), with: .color(color.opacity(0.15)))
                context.fill(RoundedRectangle(cornerRadius: 2 * s).path(in: CGRect(x: 8 * s, y: 32 * s, width: 24 * s, height: 4 * s)), with: .color(color.opacity(0.10)))

            case .wind:
                let gusts: [(CGFloat, CGFloat, CGFloat, CGFloat, Color)] = [
                    (4, 20, 10, 2, color),
                    (10, 32, 16, 3, fillDeep),
                    (6, 36, 22, 4, color.opacity(0.7)),
                    (12, 30, 28, 2.5, fillDeep),
                    (8, 18, 34, 1.5, color.opacity(0.4)),
                ]
                for (x1, x2, y, lw, c) in gusts {
                    var p = Path()
                    p.move(to: CGPoint(x: x1 * s, y: y * s))
                    p.addLine(to: CGPoint(x: x2 * s, y: y * s))
                    context.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: lw * s, lineCap: .round))
                }
            }
        }
    }
}
