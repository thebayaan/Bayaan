import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Adhkar Bento Card (`components/adhkar/AdhkarBentoCard.tsx` 1:1)

/// Exact `AdhkarBentoCard` displaying the pre-rendered paired dark/light PNG illustrations
/// for all 29 super-categories with a 2-stop `0.15 -> 0.25` gradient ONLY as missing-image fallback.
///
/// Sizing contract (`AdhkarBentoCard.tsx:26-44`):
/// - `height` is the card's TOTAL footprint (`image + label below`), keeping vertical rows uniform.
/// - Phone: `labelOverhead = ms(20)` (`ms(16)` line height + `ms(4)` top gap), `ms(13)` SemiBold, radius `ms(5)`.
/// - iPad (`isTablet: true`): `labelOverhead = 48pt` (`8pt` gap + `2 * 20pt` 2-line room), `15pt` SemiBold, radius `12pt`.
public struct AdhkarBentoCardView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public static let tabletLabelOverhead: CGFloat = 48
    public static let phoneLabelOverhead: CGFloat = BayaanScale.ms(20)

    public let category: AdhkarSuperCategoryModel
    public let engine: any BayaanEngineProtocol
    public let width: CGFloat
    public let height: CGFloat
    public let isTablet: Bool
    public let onPress: () -> Void

    @State private var artwork: BayaanPlatformImage?

    public init(
        category: AdhkarSuperCategoryModel,
        engine: any BayaanEngineProtocol,
        width: CGFloat,
        height: CGFloat,
        isTablet: Bool = false,
        onPress: @escaping () -> Void
    ) {
        self.category = category
        self.engine = engine
        self.width = width
        self.height = height
        self.isTablet = isTablet
        self.onPress = onPress
    }

    private var imageStem: String {
        if let set = engine.adhkarIllustrationForSuperCategory(category.id) {
            return theme.isDarkMode ? set.darkKey : set.lightKey
        }
        return "\(category.id)-\(theme.isDarkMode ? "dark" : "light")"
    }

    public var body: some View {
        let labelOverhead = isTablet ? Self.tabletLabelOverhead : Self.phoneLabelOverhead
        let imageHeight = max(0, height - labelOverhead)
        let radius: CGFloat = isTablet ? 12 : BayaanScale.ms(5)
        let baseColor = Color(bayaanHex: category.color)
        let displayTitle = AdhkarMetadataLookup.superCategoryDisplayTitle(category, language: language)

        Button(action: onPress) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    if let artwork {
                        #if os(iOS)
                        Image(uiImage: artwork)
                            .resizable()
                            .scaledToFill()
                        #elseif os(macOS)
                        Image(nsImage: artwork)
                            .resizable()
                            .scaledToFill()
                        #endif
                    } else {
                        // Missing-image fallback ONLY: 2-stop 0.15 -> 0.25 tinted gradient
                        LinearGradient(
                            colors: [baseColor.opacity(0.15), baseColor.opacity(0.25)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                }
                .frame(width: width, height: imageHeight)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))

                let phoneFontSize = BayaanScale.ms(13)
                let phoneLineHeight = BayaanScale.ms(16)
                // Manrope-SemiBold's natural CoreText line height (~1.366x) exceeds React Native's
                // `lineHeight: ms(16)` by ~1.89pt (~5.7px @3x) at the top ascender box; trimming
                // that excess aligns all 10 Bento card labels to the pixel while allowing 2-line wrap.
                let phoneTopTrim: CGFloat = (!isTablet && !language.isRTL)
                    ? max(0, phoneFontSize * 1.366 - phoneLineHeight)
                    : 0

                Text(displayTitle)
                    .font(BayaanFont.ui(
                        size: isTablet ? 15 : phoneFontSize,
                        weight: .semibold,
                        language: language
                    ))
                    .foregroundStyle(theme.text)
                    .lineLimit(2)
                    .lineSpacing(phoneTopTrim > 0 ? -phoneTopTrim : 0)
                    .multilineTextAlignment(.leading)
                    .padding(.top, phoneTopTrim > 0 ? -phoneTopTrim : 0)
                    .padding(.horizontal, isTablet ? 2 : BayaanScale.ms(2))
                    .frame(
                        maxWidth: .infinity,
                        minHeight: isTablet ? 40 : phoneLineHeight,
                        alignment: .topLeading
                    )
                    .padding(.top, isTablet ? 8 : BayaanScale.ms(4))
            }
            .frame(width: width, alignment: .leading)
        }
        .buttonStyle(BayaanHomeHeroPressStyle())
        .task(id: imageStem) {
            artwork = await BayaanAssetResolver.shared.loadAdhkarImageAsync(
                named: imageStem,
                maxPixelSize: 900
            )
        }
        .accessibilityLabel(displayTitle)
        .accessibilityIdentifier("adhkar_bento_card_\(category.id)")
    }
}

// MARK: - Playing Bars (`components/adhkar/PlayingBars.tsx` 1:1)

/// 3-bar audio activity indicator (`delays [0, 180, 360]ms`, `stillScales [0.5, 0.9, 0.65]`, `420ms` cycle).
public struct AdhkarPlayingBarsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let size: CGFloat
    public let color: Color
    public let active: Bool

    public init(size: CGFloat = 14, color: Color, active: Bool = true) {
        self.size = size
        self.color = color
        self.active = active
    }

    private static let stillScales: [CGFloat] = [0.5, 0.9, 0.65]
    private static let delayFractions: [Double] = [0.0, 180.0 / 420.0, 360.0 / 420.0]

    public var body: some View {
        let shouldAnimate = active && !reduceMotion
        let barWidth = max(2.0, size * 0.21)
        let gap = max(1.5, size * 0.14)

        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldAnimate)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: gap) {
                ForEach(0..<3, id: \.self) { idx in
                    let scale: CGFloat = {
                        if !shouldAnimate {
                            return Self.stillScales[idx]
                        }
                        let phase = (t / 0.42 + Self.delayFractions[idx]).truncatingRemainder(dividingBy: 1.0)
                        let tri = phase < 0.5 ? (phase * 2.0) : ((1.0 - phase) * 2.0)
                        return 0.25 + CGFloat(tri) * 0.75
                    }()
                    RoundedRectangle(cornerRadius: barWidth * 0.5, style: .continuous)
                        .fill(color)
                        .frame(width: barWidth, height: max(2.5, size * scale))
                }
            }
            .frame(width: size, height: size, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Adhkar Session Player Pill (`components/adhkar/AdhkarSessionPlayer.tsx` 1:1)

/// Floating-style pill at top of Adhkar Bento Hub whenever an Adhkar session is active.
/// Radius `ms(100)`, `36x36` artwork, `title + Dhikr X of Y`, `34x34` play/pause, `34x34` close.
public struct AdhkarSessionPlayerView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let session: AdhkarPlaybackSessionModel
    public let engine: any BayaanEngineProtocol
    public let onOpenSession: () -> Void
    public let onTogglePlayPause: () -> Void
    public let onClose: () -> Void

    @State private var artwork: BayaanPlatformImage?

    public init(
        session: AdhkarPlaybackSessionModel,
        engine: any BayaanEngineProtocol,
        onOpenSession: @escaping () -> Void,
        onTogglePlayPause: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.session = session
        self.engine = engine
        self.onOpenSession = onOpenSession
        self.onTogglePlayPause = onTogglePlayPause
        self.onClose = onClose
    }

    private var imageStem: String? {
        guard session.listId != "saved" else { return nil }
        if let set = engine.adhkarIllustrationForSuperCategory(session.listId) {
            return theme.isDarkMode ? set.darkKey : set.lightKey
        }
        return "\(session.listId)-\(theme.isDarkMode ? "dark" : "light")"
    }

    public var body: some View {
        let total = max(1, session.items.count)
        let current = min(total, Int(session.index) + 1)
        let isPlaying = session.status == .playing
        let isLoading = session.status == .loading
        let isActive = isPlaying || isLoading
        let positionLabel = AdhkarMetadataLookup.tWith(
            engine,
            "home:adhkar.dhikrPosition",
            params: [
                TranslationParam(key: "current", value: engine.formatNumber(Int64(current))),
                TranslationParam(key: "total", value: engine.formatNumber(Int64(total))),
            ],
            fallback: language == .ar ? "الذكر \(current) من \(total)" : "Dhikr \(current) of \(total)"
        )
        let artworkSize = BayaanScale.ms(36, factor: 0.2)
        let artworkRadius = BayaanScale.ms(8, factor: 0.2)
        let buttonSize = BayaanScale.ms(34, factor: 0.2)
        let iconSize = BayaanScale.ms(20, factor: 0.2)

        HStack(spacing: BayaanScale.ms(10, factor: 0.2)) {
            Button(action: onOpenSession) {
                HStack(spacing: BayaanScale.ms(10, factor: 0.2)) {
                    ZStack {
                        theme.text.opacity(0.06)
                        if let artwork {
                            #if os(iOS)
                            Image(uiImage: artwork)
                                .resizable()
                                .scaledToFill()
                            #elseif os(macOS)
                            Image(nsImage: artwork)
                                .resizable()
                                .scaledToFill()
                            #endif
                        } else {
                            Image(systemName: session.listId == "saved" ? "bookmark.fill" : "sparkles")
                                .font(.system(size: BayaanScale.ms(18, factor: 0.2), weight: .semibold))
                                .foregroundStyle(theme.textSecondary)
                        }
                    }
                    .frame(width: artworkSize, height: artworkSize)
                    .clipShape(RoundedRectangle(cornerRadius: artworkRadius, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.listTitle)
                            .font(BayaanFont.ui(size: BayaanScale.ms(13, factor: 0.2), weight: .semibold, language: language))
                            .foregroundStyle(theme.text.opacity(0.85))
                            .lineLimit(1)
                        Text(positionLabel)
                            .font(BayaanFont.ui(size: BayaanScale.ms(11, factor: 0.2), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary.opacity(0.45))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(session.listTitle), \(positionLabel)")
            .accessibilityHint(
                AdhkarMetadataLookup.t(
                    engine,
                    "home:adhkar.openPlaying",
                    fallback: language == .ar ? "فتح الذكر قيد التشغيل" : "Open the playing dhikr"
                )
            )
            .accessibilityIdentifier("adhkar_session_player_open")

            Button(action: onTogglePlayPause) {
                Group {
                    if isLoading {
                        ProgressView()
                            .scaleEffect(0.75)
                    } else {
                        BayaanIconView(
                            isActive ? .pause : .play,
                            size: iconSize,
                            color: theme.text
                        )
                    }
                }
                .frame(width: buttonSize, height: buttonSize)
                .contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.plain)
            // Above the open button, and above close so that a near miss on pause does not end the session.
            .zIndex(2)
            .accessibilityLabel(
                isActive
                    ? AdhkarMetadataLookup.t(engine, "home:adhkar.pause", fallback: language == .ar ? "إيقاف الأذكار مؤقتًا" : "Pause adhkar")
                    : AdhkarMetadataLookup.t(engine, "home:adhkar.play", fallback: language == .ar ? "تشغيل الأذكار" : "Play adhkar")
            )
            .accessibilityIdentifier("adhkar_session_player_toggle")

            Button(action: onClose) {
                BayaanIconView(.close, size: iconSize, color: theme.text.opacity(0.60))
                    .frame(width: buttonSize, height: buttonSize)
                    .contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.plain)
            .zIndex(1)
            .accessibilityLabel(
                AdhkarMetadataLookup.t(engine, "home:adhkar.stopSession", fallback: language == .ar ? "إنهاء الأذكار" : "Stop adhkar")
            )
            .accessibilityIdentifier("adhkar_session_player_close")
        }
        .padding(.horizontal, BayaanScale.ms(14, factor: 0.2))
        .padding(.vertical, BayaanScale.ms(7, factor: 0.2))
        .bayaanGlassSurface(
            in: Capsule(style: .continuous),
            interactive: true,
            showBorder: true
        )
        .task(id: imageStem ?? "none") {
            guard let stem = imageStem else {
                artwork = nil
                return
            }
            artwork = await BayaanAssetResolver.shared.loadAdhkarImageAsync(named: stem, maxPixelSize: 200)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("adhkar_session_player")
    }
}

// MARK: - Play All Button (`components/adhkar/PlayAllButton.tsx` 1:1)

public struct AdhkarPlayAllButtonView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.isEnabled) private var isEnabled

    public let state: PlayAllButtonStateModel
    public let engine: (any BayaanEngineProtocol)?
    public let action: () -> Void

    public init(
        state: PlayAllButtonStateModel,
        engine: (any BayaanEngineProtocol)? = nil,
        action: @escaping () -> Void
    ) {
        self.state = state
        self.engine = engine
        self.action = action
    }

    private var label: String {
        switch state {
        case .idle: return text("player:adhkar.playAll", en: "Play All", ar: "تشغيل الكل")
        case .playing: return text("common:actions.pause", en: "Pause", ar: "إيقاف مؤقت")
        case .paused: return text("player:adhkar.resume", en: "Resume", ar: "استئناف")
        }
    }

    private var spokenLabel: String {
        switch state {
        case .idle: return text("player:adhkar.a11y.playAll", en: "Play all", ar: "تشغيل الكل")
        case .playing: return text("player:adhkar.a11y.pauseAll", en: "Pause all", ar: "إيقاف الكل مؤقتًا")
        case .paused: return text("player:adhkar.a11y.resumeAll", en: "Resume all", ar: "استئناف الكل")
        }
    }

    private func text(_ key: String, en: String, ar: String) -> String {
        let fallback = language == .ar ? ar : en
        return engine.map { AdhkarMetadataLookup.t($0, key, fallback: fallback) } ?? fallback
    }

    public var body: some View {
        let color = isEnabled ? theme.text : theme.textSecondary

        Button(action: action) {
            HStack(spacing: BayaanScale.ms(4)) {
                BayaanIconView(state == .playing ? .pause : .play, size: BayaanScale.ms(16), color: color)
                Text(label)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .fixedSize()
            }
            .contentShape(Rectangle().inset(by: -10))
        }
        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.96))
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityLabel(spokenLabel)
        .accessibilityIdentifier("adhkar_play_all_button")
    }
}

// MARK: - Empty Adhkar List

/// Shown for a list that has no adhkar or no longer exists.
struct AdhkarNoneFoundView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let engine: any BayaanEngineProtocol

    var body: some View {
        Text(AdhkarMetadataLookup.t(engine, "home:adhkar.noneFound", fallback: language == .ar ? "لم يتم العثور على أذكار" : "No adhkar found"))
            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .regular, language: language))
            .foregroundStyle(theme.textSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("adhkar_none_found")
    }
}

// MARK: - Jump Pill (`components/adhkar/AdhkarJumpPill.tsx` 1:1)

public enum AdhkarJumpDirection: Sendable {
    case up
    case down
}

public struct AdhkarJumpPillView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let direction: AdhkarJumpDirection
    public let isPlaying: Bool
    public let engine: (any BayaanEngineProtocol)?
    public let onPress: () -> Void

    public init(
        direction: AdhkarJumpDirection,
        isPlaying: Bool,
        engine: (any BayaanEngineProtocol)? = nil,
        onPress: @escaping () -> Void
    ) {
        self.direction = direction
        self.isPlaying = isPlaying
        self.engine = engine
        self.onPress = onPress
    }

    public var body: some View {
        let fallback = language == .ar ? "قيد التشغيل" : "Now playing"
        let label = engine.map {
            AdhkarMetadataLookup.t($0, "home:adhkar.jumpToPlaying", fallback: fallback)
        } ?? fallback
        Button(action: onPress) {
            HStack(spacing: BayaanScale.ms(7)) {
                AdhkarPlayingBarsView(size: BayaanScale.ms(12), color: theme.primary, active: isPlaying)
                Text(label)
                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                Image(systemName: direction == .up ? "chevron.up" : "chevron.down")
                    .font(.system(size: BayaanScale.ms(11), weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
            }
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(9))
        }
        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.96))
        .bayaanGlassSurface(in: Capsule(style: .continuous), interactive: true, showBorder: true)
        .shadow(color: Color.black.opacity(0.12), radius: 8, y: 4)
        .transition(.opacity.animation(.easeInOut(duration: 0.15)))
        .accessibilityIdentifier("adhkar_jump_pill")
    }
}

// MARK: - Category Section Header (`components/adhkar/CategorySectionHeader.tsx` 1:1)

public struct AdhkarCategorySectionHeaderView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let title: String

    public init(title: String) {
        self.title = title
    }

    public var body: some View {
        Text(title.uppercased())
            .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .bold, language: language))
            .tracking(BayaanTypographyRegistry.safeTracking(1.0, for: language))
            .foregroundStyle(theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, BayaanScale.ms(14))
            .padding(.bottom, BayaanScale.ms(8))
    }
}
