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

// MARK: - Main-Actor Adhkar Text Parse Cache (Zero FFI/SQLite Overhead in SwiftUI `body`)

@MainActor
private final class AdhkarTextParseCache {
    static let shared = AdhkarTextParseCache()

    struct ArabicKey: Hashable {
        let engineId: ObjectIdentifier
        let dhikrId: String
        let arabic: String
    }

    struct LatinKey: Hashable {
        let engineId: ObjectIdentifier
        let text: String
    }

    struct CardLabelKey: Hashable {
        let engineId: ObjectIdentifier
        let arabic: String
        let translation: String?
    }

    enum ArabicBlock {
        case text([AdhkarArabicSegmentModel])
        case quran(AdhkarArabicSegmentModel, Int)
    }

    struct ParsedArabicEntry {
        let segments: [AdhkarArabicSegmentModel]
        let resolvedTexts: [String]
        let hasQuranSegments: Bool
        let blocks: [ArabicBlock]
    }

    private static let maxEntries = 1024

    private var arabicCache: [ArabicKey: ParsedArabicEntry] = [:]
    private var transliterationCache: [LatinKey: [AdhkarArabicSegmentModel]] = [:]
    private var translationCache: [LatinKey: [AdhkarTranslationSegmentModel]] = [:]
    private var cardLabelCache: [CardLabelKey: String] = [:]

    private init() {}

    func parsedArabic(
        dhikrId: String,
        arabic: String,
        engine: any BayaanEngineProtocol
    ) -> ParsedArabicEntry {
        let key = ArabicKey(engineId: ObjectIdentifier(engine), dhikrId: dhikrId, arabic: arabic)
        if let cached = arabicCache[key] {
            return cached
        }
        let resolved = try? engine.adhkarResolvedQuranPassages(dhikrId: dhikrId)
        let ranges = resolved?.ranges ?? ((try? engine.adhkarQuranPassagesForDhikr(dhikrId))?.ranges ?? [])
        let resolvedTexts = resolved?.resolvedTexts ?? []
        let segments = engine.adhkarParseArabicSegments(arabic: arabic, quranRanges: ranges)
        let hasQuranSegments = segments.contains(where: { $0.quranIndex != nil })
        let blocks = hasQuranSegments ? Self.groupBlocks(segments) : []
        let entry = ParsedArabicEntry(
            segments: segments,
            resolvedTexts: resolvedTexts,
            hasQuranSegments: hasQuranSegments,
            blocks: blocks
        )
        // Avoid caching unresolved Quran passages before background DB hydration finishes.
        if AdhkarPassageText.isComplete(passageCount: ranges.count, resolvedTexts: resolvedTexts) {
            if arabicCache.count >= Self.maxEntries {
                arabicCache.removeAll(keepingCapacity: true)
            }
            arabicCache[key] = entry
        }
        return entry
    }

    func transliterationSegments(
        text: String,
        engine: any BayaanEngineProtocol
    ) -> [AdhkarArabicSegmentModel] {
        let key = LatinKey(engineId: ObjectIdentifier(engine), text: text)
        if let cached = transliterationCache[key] {
            return cached
        }
        let segments = engine.adhkarParseArabicSegments(arabic: text, quranRanges: [])
        if transliterationCache.count >= Self.maxEntries {
            transliterationCache.removeAll(keepingCapacity: true)
        }
        transliterationCache[key] = segments
        return segments
    }

    func translationSegments(
        text: String,
        engine: any BayaanEngineProtocol
    ) -> [AdhkarTranslationSegmentModel] {
        let key = LatinKey(engineId: ObjectIdentifier(engine), text: text)
        if let cached = translationCache[key] {
            return cached
        }
        let segments = engine.adhkarSegmentTranslation(text)
        if translationCache.count >= Self.maxEntries {
            translationCache.removeAll(keepingCapacity: true)
        }
        translationCache[key] = segments
        return segments
    }

    func cardLabel(
        arabic: String,
        translation: String?,
        engine: any BayaanEngineProtocol
    ) -> String {
        let key = CardLabelKey(engineId: ObjectIdentifier(engine), arabic: arabic, translation: translation)
        if let cached = cardLabelCache[key] {
            return cached
        }
        let label = engine.adhkarCardLabel(arabic: arabic, translation: translation)
        if cardLabelCache.count >= Self.maxEntries {
            cardLabelCache.removeAll(keepingCapacity: true)
        }
        cardLabelCache[key] = label
        return label
    }

    private static func groupBlocks(_ segments: [AdhkarArabicSegmentModel]) -> [ArabicBlock] {
        var blocks: [ArabicBlock] = []
        for seg in segments {
            if let qIdx = seg.quranIndex {
                blocks.append(.quran(seg, Int(qIdx)))
                continue
            }
            let trimmed = seg.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let cleanSeg = AdhkarArabicSegmentModel(kind: seg.kind, text: trimmed, quranIndex: nil)
            if case var .text(existing) = blocks.last {
                existing.append(cleanSeg)
                blocks[blocks.count - 1] = .text(existing)
            } else {
                blocks.append(.text([cleanSeg]))
            }
        }
        return blocks
    }
}

// MARK: - Arabic Text + Digital Khatt Quran Passage Renderer (`AdhkarArabicText.tsx` 1:1)

/// Renders dhikr Arabic text segmented by Rust (`engine.adhkarResolvedQuranPassages` +
/// `engine.adhkarParseArabicSegments` covering all 55 Digital Khatt Quran-mapped rows):
/// - `.dhikr`: `"ScheherazadeNew-Regular"` at `fontSize`, `theme.text`
/// - `.narration`: `0.8x` fontSize, `theme.textSecondary`
/// - `.addition`: `0.75` opacity
/// - Quran passage segments (`quranIndex != nil`): Hafs Mushaf words with ornate `U+06DD` ayah
///   rosettes in the mushaf font and weight of `quranStyle`, with the size and colour of their kind,
///   zero background card box, physical right alignment, `gap = fontSize * 0.4`.
public struct AdhkarArabicTextView: View {
    @Environment(\.bayaanTheme) private var theme

    public let dhikrId: String
    public let arabic: String
    public let fontSize: CGFloat
    public let engine: any BayaanEngineProtocol
    public let alignment: TextAlignment
    public let quranStyle: AdhkarQuranTextStyle

    public init(
        dhikrId: String,
        arabic: String,
        fontSize: CGFloat,
        engine: any BayaanEngineProtocol,
        alignment: TextAlignment = .trailing,
        quranStyle: AdhkarQuranTextStyle = AdhkarQuranTextStyle()
    ) {
        self.dhikrId = dhikrId
        self.arabic = arabic
        self.fontSize = fontSize
        self.engine = engine
        self.alignment = alignment
        self.quranStyle = quranStyle
    }

    // Inside `.environment(\.layoutDirection, .rightToLeft)`, `.leading` is the physical RIGHT edge
    // matching `writingDirection: 'rtl', textAlign: 'right'` in `DhikrReader.tsx:314-315`.
    private var rtlTextAlign: TextAlignment { alignment == .center ? .center : .leading }
    private var frameAlign: Alignment { alignment == .center ? .center : .leading }

    public var body: some View {
        let parsed = AdhkarTextParseCache.shared.parsedArabic(
            dhikrId: dhikrId,
            arabic: arabic,
            engine: engine
        )
        let segments = parsed.segments
        let resolvedTexts = parsed.resolvedTexts
        let scaledSize = BayaanScale.ms(fontSize)
        let hAlign: HorizontalAlignment = alignment == .center ? .center : .leading

        Group {
            if parsed.hasQuranSegments {
                let blocks = parsed.blocks
                VStack(alignment: hAlign, spacing: scaledSize * 0.40) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                        switch block {
                        case let .quran(seg, idx):
                            if let quranText = AdhkarPassageText.resolved(idx, in: resolvedTexts) {
                                quranPassage(quranText, segment: seg, scaledSize: scaledSize)
                            } else {
                                // The mushaf fonts are made for the mushaf's own spelling, not the row's.
                                textBlock([seg], scaledSize: scaledSize)
                            }
                        case let .text(textSegments):
                            textBlock(textSegments, scaledSize: scaledSize)
                        }
                    }
                }
            } else if segments.isEmpty {
                Text(arabic)
                    .font(MushafFontLoader.shared.scheherazadeRegularFont(size: scaledSize))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(rtlTextAlign)
                    .frame(maxWidth: .infinity, alignment: frameAlign)
            } else {
                combinedAttributedText(segments: segments, scaledSize: scaledSize)
                    .multilineTextAlignment(rtlTextAlign)
                    .frame(maxWidth: .infinity, alignment: frameAlign)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    /// The Digital Khatt fonts have `asc+desc = 2.20em` and `hhea.lineGap = 0.20em`
    /// (`2.40em` natural Skia pitch = ~202px @3x at ms(26)); SwiftUI adds `.lineSpacing`
    /// directly on top of `asc+desc`, so `size * 0.20` matches SkiaVerseText 1:1.
    private func quranPassage(
        _ text: String,
        segment: AdhkarArabicSegmentModel,
        scaledSize: CGFloat
    ) -> some View {
        let size = scaledSize * AdhkarSegmentTone.scale(for: segment.kind)
        return Text(text)
            .font(
                MushafFontLoader.shared.digitalKhattReadingFont(
                    for: quranStyle.renderer,
                    rewayah: .hafs,
                    size: size
                )
            )
            .foregroundStyle(AdhkarSegmentTone.color(for: segment.kind, theme: theme))
            .lineSpacing(size * 0.20)
            .multilineTextAlignment(rtlTextAlign)
            .frame(maxWidth: .infinity, alignment: frameAlign)
            .modifier(AdhkarGlyphStrokeModifier(strokeWidth: quranStyle.strokeWidth(fontSize: size)))
            // The mushaf words carry marks and an ayah sign that VoiceOver cannot read.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(segment.text)
    }

    /// `ScheherazadeNew-Regular` natural hhea height is `2.04em` vs RN `lineHeight: 1.80em`
    /// (excess `0.24em` sits in the top ascender padding above Bismillah).
    private func textBlock(_ segments: [AdhkarArabicSegmentModel], scaledSize: CGFloat) -> some View {
        combinedAttributedText(segments: segments, scaledSize: scaledSize)
            .multilineTextAlignment(rtlTextAlign)
            .padding(.top, alignment == .center ? 0 : -scaledSize * 0.24)
            .frame(maxWidth: .infinity, alignment: frameAlign)
    }

    private func styledSegmentText(_ segment: AdhkarArabicSegmentModel, scaledSize: CGFloat) -> Text {
        let size = scaledSize * AdhkarSegmentTone.scale(for: segment.kind)
        return Text(segment.text)
            .font(MushafFontLoader.shared.scheherazadeRegularFont(size: size))
            .foregroundStyle(AdhkarSegmentTone.color(for: segment.kind, theme: theme))
    }

    private func combinedAttributedText(segments: [AdhkarArabicSegmentModel], scaledSize: CGFloat) -> Text {
        var result = Text("")
        for (index, seg) in segments.enumerated() {
            if index > 0 {
                result = Text("\(result) ")
            }
            result = Text("\(result)\(styledSegmentText(seg, scaledSize: scaledSize))")
        }
        return result
    }
}

// MARK: - Latin Text Renderer (`AdhkarLatinText.tsx` 1:1)

public enum AdhkarLatinVariant: String, Hashable, Sendable {
    case translation
    case transliteration
}

/// Renders translation (`adhkarSegmentTranslation`) or transliteration (`adhkarParseArabicSegments`)
/// strictly matching `origin/develop/components/adhkar/AdhkarLatinText.tsx`:
/// - `translation`: `.dhikr` (base), `.narration` (0.85x, faded 0.30), `.reference` (0.75x, faded 0.30,
///   newline before non-digit reference labels like `Soorah al-Ikhlaas 112`).
/// - `transliteration`: `.dhikr` (base), `.narration` (0.85x, faded 0.30), `.addition` (base size, faded 0.25).
public struct AdhkarLatinTextView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let text: String
    public let variant: AdhkarLatinVariant
    public let fontSize: CGFloat
    public let isItalicBase: Bool
    public let baseColor: Color
    public let engine: (any BayaanEngineProtocol)?
    public let alignment: TextAlignment
    /// `nil` means light for italic text and regular otherwise.
    public let weight: Font.Weight?
    /// Extra space between lines, as a part of the font size.
    public let lineSpacingRatio: CGFloat

    public init(
        text: String,
        variant: AdhkarLatinVariant = .translation,
        fontSize: CGFloat,
        isItalicBase: Bool = false,
        baseColor: Color,
        engine: (any BayaanEngineProtocol)? = nil,
        alignment: TextAlignment = .leading,
        weight: Font.Weight? = nil,
        lineSpacingRatio: CGFloat = 0.55
    ) {
        self.text = text
        self.variant = variant
        self.fontSize = fontSize
        self.isItalicBase = isItalicBase
        self.baseColor = baseColor
        self.engine = engine
        self.alignment = alignment
        self.weight = weight
        self.lineSpacingRatio = lineSpacingRatio
    }

    private static func isAsciiDigitsOnly(_ s: String) -> Bool {
        !s.isEmpty && s.unicodeScalars.allSatisfy { $0.value >= 48 && $0.value <= 57 }
    }

    public var body: some View {
        let scaled = BayaanScale.ms(fontSize)
        let weight: Font.Weight = self.weight ?? (isItalicBase ? .light : .regular)
        let combined: Text = {
            switch variant {
            case .transliteration:
                let segments = engine.map {
                    AdhkarTextParseCache.shared.transliterationSegments(text: text, engine: $0)
                } ?? []
                guard !segments.isEmpty else {
                    let base = Text(text)
                        .font(BayaanFont.ui(size: scaled, weight: weight, language: language))
                        .foregroundStyle(baseColor)
                    return isItalicBase ? base.italic() : base
                }
                var acc = Text("")
                for (idx, seg) in segments.enumerated() {
                    if idx > 0 {
                        acc = Text("\(acc) ")
                    }
                    let segSize: CGFloat
                    let segColor: Color
                    switch seg.kind {
                    case .dhikr:
                        segSize = scaled
                        segColor = baseColor
                    case .narration:
                        segSize = scaled * 0.85
                        segColor = baseColor.opacity(0.70)
                    case .addition:
                        segSize = scaled
                        segColor = baseColor.opacity(0.75)
                    }
                    let chunk = Text(seg.text)
                        .font(BayaanFont.ui(size: segSize, weight: weight, language: language))
                        .foregroundStyle(segColor)
                    let styled = isItalicBase ? chunk.italic() : chunk
                    acc = Text("\(acc)\(styled)")
                }
                return acc

            case .translation:
                let segments = engine.map {
                    AdhkarTextParseCache.shared.translationSegments(text: text, engine: $0)
                } ?? []
                guard !segments.isEmpty else {
                    let base = Text(text)
                        .font(BayaanFont.ui(size: scaled, weight: weight, language: language))
                        .foregroundStyle(baseColor)
                    return isItalicBase ? base.italic() : base
                }
                var acc = Text("")
                for (idx, seg) in segments.enumerated() {
                    if idx > 0 {
                        let sep = (seg.kind == .reference && !Self.isAsciiDigitsOnly(seg.text)) ? "\n" : " "
                        acc = Text("\(acc)\(sep)")
                    }
                    let segSize: CGFloat
                    let segColor: Color
                    switch seg.kind {
                    case .dhikr:
                        segSize = scaled
                        segColor = baseColor
                    case .narration:
                        segSize = scaled * 0.85
                        segColor = baseColor.opacity(0.70)
                    case .reference:
                        segSize = scaled * 0.75
                        segColor = baseColor.opacity(0.70)
                    }
                    let chunk = Text(seg.text)
                        .font(BayaanFont.ui(size: segSize, weight: weight, language: language))
                        .foregroundStyle(segColor)
                    let styled = isItalicBase ? chunk.italic() : chunk
                    acc = Text("\(acc)\(styled)")
                }
                return acc
            }
        }()
        return combined
            .lineSpacing(scaled * lineSpacingRatio)
            .multilineTextAlignment(alignment)
            .frame(maxWidth: .infinity, alignment: alignment == .center ? .center : .leading)
            .environment(\.layoutDirection, .leftToRight)
    }
}

// MARK: - Manuscript Dhikr List Item Card (`components/adhkar/DhikrListItem.tsx` 1:1)

public struct DhikrListItemCardView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let dhikr: DhikrItem
    public let indexNumber: Int
    public let isCurrent: Bool
    public let isPlaying: Bool
    public let showTranslation: Bool
    public let fillHeight: Bool
    public let quranStyle: AdhkarQuranTextStyle
    public let engine: any BayaanEngineProtocol
    public let onPress: () -> Void

    public init(
        dhikr: DhikrItem,
        indexNumber: Int,
        isCurrent: Bool,
        isPlaying: Bool,
        showTranslation: Bool = true,
        fillHeight: Bool = false,
        quranStyle: AdhkarQuranTextStyle = AdhkarQuranTextStyle(),
        engine: any BayaanEngineProtocol,
        onPress: @escaping () -> Void
    ) {
        self.dhikr = dhikr
        self.indexNumber = indexNumber
        self.isCurrent = isCurrent
        self.isPlaying = isPlaying
        self.showTranslation = showTranslation
        self.fillHeight = fillHeight
        self.quranStyle = quranStyle
        self.engine = engine
        self.onPress = onPress
    }

    public var body: some View {
        let cardBg: Color = isCurrent
            ? theme.cardRGBA.mixed(with: theme.textRGBA, weight: 0.06).color
            : theme.card
        let repeatText: String? = {
            if dhikr.repeatCount > 1 {
                return AdhkarMetadataLookup.tWith(
                    engine,
                    "player:adhkar.repeatTimes",
                    params: [
                        TranslationParam(key: "times", value: engine.formatNumber(Int64(dhikr.repeatCount))),
                    ],
                    fallback: language == .ar ? "التكرار ×\(dhikr.repeatCount)" : "Repeat \(dhikr.repeatCount)×"
                )
            }
            return nil
        }()

        Button(action: onPress) {
            VStack(spacing: BayaanScale.ms(12)) {
                // Ornate manuscript header bar: hairline — number / playing bars — hairline
                HStack(spacing: BayaanScale.ms(10)) {
                    Rectangle()
                        .fill(theme.text.opacity(0.12))
                        .frame(height: 0.5)

                    HStack(spacing: BayaanScale.ms(6)) {
                        Text(engine.formatNumber(Int64(indexNumber)))
                            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .semibold, language: language))
                            .foregroundStyle(isCurrent ? theme.primary : theme.textSecondary)
                        if isCurrent {
                            AdhkarPlayingBarsView(
                                size: BayaanScale.ms(11),
                                color: theme.primary,
                                active: isPlaying
                            )
                        }
                    }

                    Rectangle()
                        .fill(theme.text.opacity(0.12))
                        .frame(height: 0.5)
                }

                AdhkarArabicTextView(
                    dhikrId: dhikr.id,
                    arabic: dhikr.arabic,
                    fontSize: 18,
                    engine: engine,
                    alignment: .center,
                    quranStyle: quranStyle
                )

                if showTranslation, !dhikr.translation.isEmpty {
                    // Manrope's own line height is 1.366em; RN sets 20 for 13.
                    AdhkarLatinTextView(
                        text: dhikr.translation,
                        variant: .translation,
                        fontSize: 13,
                        isItalicBase: true,
                        baseColor: theme.textSecondary,
                        engine: engine,
                        alignment: .center,
                        weight: .regular,
                        lineSpacingRatio: 0.17
                    )
                }

                if fillHeight {
                    Spacer(minLength: 0)
                }

                // Ornate footer bar: repeat badge or 6pt centered ornamental dot
                HStack(spacing: BayaanScale.ms(10)) {
                    Rectangle()
                        .fill(theme.text.opacity(0.10))
                        .frame(height: 0.5)

                    if let repeatText {
                        Text(repeatText)
                            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .fixedSize(horizontal: true, vertical: false)
                    } else {
                        Circle()
                            .fill(theme.text.opacity(0.22))
                            .frame(width: BayaanScale.ms(6), height: BayaanScale.ms(6))
                    }

                    Rectangle()
                        .fill(theme.text.opacity(0.10))
                        .frame(height: 0.5)
                }
            }
            .padding(BayaanScale.ms(16))
            .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .top)
            .background(
                cardBg,
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous)
                    .strokeBorder(
                        isCurrent ? theme.primary.opacity(0.32) : theme.text.opacity(0.06),
                        lineWidth: isCurrent ? 1 : 0.5
                    )
            )
        }
        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.985))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            AdhkarTextParseCache.shared.cardLabel(
                arabic: dhikr.arabic,
                translation: dhikr.translation.isEmpty ? nil : dhikr.translation,
                engine: engine
            )
        )
        .accessibilityIdentifier("dhikr_list_item_\(dhikr.id)")
    }
}

// MARK: - Exact Tasbeeh Counter (`components/adhkar/TasbeehCounter.tsx` 1:1 — ZERO SVG Progress Arc!)

/// Concentric circular Tasbeeh Counter matching `origin/develop/components/adhkar/TasbeehCounter.tsx` 1:1:
/// - Outer circle: `ms(200)` diameter with `ms(4)` border (`#22C55E` at target, `primary @ 0.30` otherwise)
/// - Translucent overlay inside outer circle (`#22C55E @ 0.15` / `primary @ 0.10`)
/// - Inner circle: `ms(170)` diameter with numeric count (`ms(52)` Bold), `/ target` (`ms(24)`),
///   status/check badge, and percentage label — **strictly NO SVG progress arc!**
/// - Tap scale animation (`1.0 -> 0.95` 50ms -> `1.0` 100ms), Light tap haptic, Success haptic on exact
///   target hit, Medium reset haptic, and Rust `UserDb` persistence (`dhikrCountKey` scoping).
public struct TasbeehCounterView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.scenePhase) private var scenePhase
    @Environment(BayaanAnalyticsPolicyCoordinator.self) private var analytics: BayaanAnalyticsPolicyCoordinator?

    public static let successColor = Color(bayaanHex: "#22C55E")

    public let dhikrId: String
    public let targetCount: Int
    public let superCategory: AdhkarSuperCategoryModel?
    public let engine: any BayaanEngineProtocol
    @Bindable public var collectionStore: UserCollectionStore

    @State private var tapScale: CGFloat = 1.0
    @State private var localCount: Int = 0
    @State private var resolvedCountKey: String
    @State private var tapAnimationTask: Task<Void, Never>?
    @State private var debounceFlushTask: Task<Void, Never>?
    @State private var inFlightCommitTask: Task<Void, Never>?
    @State private var pendingIncrements: Int = 0
    @State private var activeCommitCount: Int = 0
    /// The day `localCount` belongs to. Pending taps were always made on this day.
    @State private var countedAt: LocalTimeContext = .now()

    public init(
        dhikrId: String,
        targetCount: Int,
        superCategory: AdhkarSuperCategoryModel? = nil,
        engine: any BayaanEngineProtocol,
        collectionStore: UserCollectionStore
    ) {
        self.dhikrId = dhikrId
        self.targetCount = max(1, targetCount)
        self.superCategory = superCategory
        self.engine = engine
        self.collectionStore = collectionStore
        self._resolvedCountKey = State(
            initialValue: AdhkarMetadataLookup.countKey(
                dhikrId: dhikrId,
                superCategory: superCategory,
                engine: engine
            )
        )
    }

    private var keyIdentity: String {
        "\(superCategory?.id ?? "")|\(dhikrId)"
    }

    private var countKey: String {
        resolvedCountKey
    }

    public var body: some View {
        let count = localCount
        let safeTarget = max(1, targetCount)
        let targetReached = count >= safeTarget
        let progress = min(1.0, Double(count) / Double(safeTarget))
        let percentage = Int((progress * 100.0).rounded())

        let outerDiameter = BayaanScale.ms(200)
        let innerDiameter = BayaanScale.ms(170)
        let borderWidth = BayaanScale.ms(4)

        VStack(spacing: 0) {
            Button(action: handleTap) {
                ZStack {
                    // Outer concentric ring (ms(200), ms(4) border — ZERO SVG progress arc)
                    Circle()
                        .fill(
                            targetReached
                                ? Self.successColor.opacity(0.10)
                                : theme.primary.opacity(0.08)
                        )
                        .overlay {
                            // Translucent progress overlay matching TasbeehCounter.tsx:109-118
                            Circle()
                                .fill(
                                    targetReached
                                        ? Self.successColor.opacity(0.15)
                                        : theme.primary.opacity(0.10)
                                )
                        }
                        .overlay {
                            Circle()
                                .strokeBorder(
                                    targetReached
                                        ? Self.successColor
                                        : theme.primary.opacity(0.30),
                                    lineWidth: borderWidth
                                )
                        }
                        .frame(width: outerDiameter, height: outerDiameter)

                    // Inner concentric circle (ms(170), 1pt border@0.20)
                    Circle()
                        .fill(theme.card)
                        .overlay {
                            Circle()
                                .strokeBorder(theme.border.opacity(0.20), lineWidth: 1)
                        }
                        .frame(width: innerDiameter, height: innerDiameter)
                        .overlay {
                            VStack(spacing: 0) {
                                HStack(alignment: .firstTextBaseline, spacing: 0) {
                                    Text(engine.formatNumber(Int64(count)))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(52), weight: .bold, language: language))
                                        .monospacedDigit()
                                        .foregroundStyle(targetReached ? Self.successColor : theme.primary)
                                    Text(" / ")
                                        .font(BayaanFont.ui(size: BayaanScale.ms(24), weight: .regular, language: language))
                                        .foregroundStyle(theme.textSecondary)
                                    Text(engine.formatNumber(Int64(safeTarget)))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(24), weight: .medium, language: language))
                                        .monospacedDigit()
                                        .foregroundStyle(theme.textSecondary)
                                }
                                // Three digits and large text sizes shrink instead of wrapping.
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                                .environment(\.layoutDirection, .leftToRight)

                                if targetReached {
                                    HStack(spacing: BayaanScale.ms(4)) {
                                        FeatherCheckCircleIconView(
                                            size: BayaanScale.ms(20),
                                            color: Self.successColor
                                        )
                                        Text(AdhkarMetadataLookup.t(engine, "player:adhkar.tasbeeh.complete", fallback: language == .ar ? "اكتمل" : "Complete"))
                                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                                            .foregroundStyle(Self.successColor)
                                    }
                                    .padding(.top, BayaanScale.ms(8))
                                } else {
                                    Text(AdhkarMetadataLookup.t(engine, "player:adhkar.tasbeeh.tapToCount", fallback: language == .ar ? "اضغط للعدّ" : "Tap to count"))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: language))
                                        .foregroundStyle(theme.textSecondary)
                                        .padding(.top, BayaanScale.ms(8))
                                }

                                Text(
                                    AdhkarMetadataLookup.tWith(
                                        engine,
                                        "player:adhkar.tasbeeh.percent",
                                        params: [TranslationParam(key: "value", value: engine.formatNumber(Int64(percentage)))],
                                        fallback: language == .ar ? "\(percentage)٪" : "\(percentage)%"
                                    )
                                )
                                    .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
                                    .monospacedDigit()
                                    .foregroundStyle(theme.textSecondary.opacity(0.70))
                                    .padding(.top, BayaanScale.ms(4))
                            }
                            .padding(.horizontal, 1)
                        }
                }
                .scaleEffect(tapScale)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                AdhkarMetadataLookup.tWith(
                    engine,
                    "player:adhkar.tasbeeh.a11yLabel",
                    params: [
                        TranslationParam(key: "current", value: engine.formatNumber(Int64(count))),
                        TranslationParam(key: "target", value: engine.formatNumber(Int64(safeTarget))),
                    ],
                    fallback: language == .ar ? "عدّاد التسبيح، \(count) من \(safeTarget)" : "Tasbeeh counter, \(count) of \(safeTarget)"
                )
            )
            .accessibilityHint(
                AdhkarMetadataLookup.t(engine, "player:adhkar.tasbeeh.a11yHint", fallback: language == .ar ? "اضغط لزيادة العدد" : "Tap to increment count")
            )
            .accessibilityIdentifier("tasbeeh_counter_tap_area")

            Button(action: handleReset) {
                HStack(spacing: BayaanScale.ms(6)) {
                    BayaanExtendedIconView(
                        .featherRefreshCw,
                        size: BayaanScale.ms(18),
                        color: theme.textSecondary
                    )
                    Text(AdhkarMetadataLookup.t(engine, "common:actions.reset", fallback: language == .ar ? "إعادة تعيين" : "Reset"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                }
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.vertical, BayaanScale.ms(10))
                .background(
                    theme.border.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
                )
                .contentShape(RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, BayaanScale.ms(20))
            .accessibilityLabel(
                AdhkarMetadataLookup.t(engine, "player:adhkar.tasbeeh.resetA11yLabel", fallback: language == .ar ? "إعادة تعيين العدّاد" : "Reset counter")
            )
            .accessibilityHint(
                AdhkarMetadataLookup.t(engine, "player:adhkar.tasbeeh.resetA11yHint", fallback: language == .ar ? "يُعيد العدد إلى الصفر" : "Resets the count to zero")
            )
            .accessibilityIdentifier("tasbeeh_counter_reset_button")
        }
        .padding(.vertical, BayaanScale.ms(20))
        .frame(maxWidth: .infinity)
        .onAppear {
            syncCountFromRust()
        }
        .onChange(of: keyIdentity) { _, _ in
            let previousKey = resolvedCountKey
            commitPendingIncrements(forKey: previousKey)
            resolvedCountKey = AdhkarMetadataLookup.countKey(
                dhikrId: dhikrId,
                superCategory: superCategory,
                engine: engine
            )
            syncCountFromRust()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                // Re-sync on foreground return for midnight rollover and external widget taps.
                syncCountFromRust()
            } else {
                commitPendingIncrements(forKey: countKey)
            }
        }
        .onChange(of: collectionStore.adhkarDailySummary) { _, _ in
            if pendingIncrements == 0 && activeCommitCount == 0 {
                localCount = Int(collectionStore.completedCount(for: countKey))
                countedAt = .now()
            }
        }
        .onDisappear {
            tapAnimationTask?.cancel()
            tapAnimationTask = nil
            tapScale = 1.0
            commitPendingIncrements(forKey: countKey)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tasbeeh_counter")
    }

    private func syncCountFromRust() {
        let now = LocalTimeContext.now()
        collectionStore.loadAdhkarDailySummary(at: now)
        if pendingIncrements == 0 && activeCommitCount == 0 {
            localCount = Int(collectionStore.completedCount(for: countKey))
            countedAt = now
        }
    }

    nonisolated static func isNewDay(_ now: LocalTimeContext, since countedAt: LocalTimeContext) -> Bool {
        now.localYmd != countedAt.localYmd
    }

    /// The reader can stay open over midnight: yesterday's taps are saved to yesterday and the count
    /// goes to today's before anything is added to it (`refreshCountsForToday`, `adhkarStore.ts:299`).
    private func startNewDayIfNeeded(now: LocalTimeContext) {
        guard Self.isNewDay(now, since: countedAt) else { return }
        commitPendingIncrements(forKey: countKey)
        collectionStore.loadAdhkarDailySummary(at: now)
        localCount = Int(collectionStore.completedCount(for: countKey))
        countedAt = now
    }

    private func animateTap() {
        tapAnimationTask?.cancel()
        withAnimation(.easeOut(duration: 0.05)) {
            tapScale = 0.95
        }
        tapAnimationTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(55))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.10)) {
                tapScale = 1.0
            }
        }
    }

    private func handleTap() {
        animateTap()
        startNewDayIfNeeded(now: .now())
        let nextCount = localCount + 1
        localCount = nextCount
        pendingIncrements += 1
        scheduleDebouncedFlush()

        #if os(iOS)
        BayaanHaptics.impact(.light)
        if nextCount == targetCount {
            BayaanHaptics.success()
        }
        #endif
        if nextCount == targetCount {
            analytics?.captureAdhkar(.tasbeehCompleted(dhikrId: dhikrId, targetCount: targetCount))
        }
    }

    private func scheduleDebouncedFlush() {
        debounceFlushTask?.cancel()
        let key = countKey
        debounceFlushTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            commitPendingIncrements(forKey: key)
        }
    }

    private func commitPendingIncrements(forKey key: String) {
        debounceFlushTask?.cancel()
        debounceFlushTask = nil
        guard pendingIncrements > 0 else { return }
        let countToCommit = pendingIncrements
        pendingIncrements = 0
        activeCommitCount += 1

        let previousTask = inFlightCommitTask
        let eng = engine
        let safeTarget = UInt32(max(1, targetCount))
        let tappedAt = countedAt
        let store = collectionStore

        inFlightCommitTask = Task { @MainActor in
            await previousTask?.value
            let lastCount: Int? = await Task.detached(priority: .userInitiated) {
                var latest: Int?
                for _ in 0..<countToCommit {
                    if let updated = try? eng.incrementAdhkarProgress(
                        dhikrKey: key,
                        time: tappedAt,
                        targetCount: safeTarget,
                        wrapAtTarget: false
                    ) {
                        latest = Int(updated.count)
                    }
                }
                return latest
            }.value

            activeCommitCount = max(0, activeCommitCount - 1)
            let now = LocalTimeContext.now()
            store.loadAdhkarDailySummary(at: now)
            if key == countKey && pendingIncrements == 0 && activeCommitCount == 0 {
                if let lastCount, !Self.isNewDay(now, since: tappedAt) {
                    localCount = lastCount
                } else {
                    localCount = Int(store.completedCount(for: key))
                }
                countedAt = now
            }
        }
    }

    private func handleReset() {
        let now = LocalTimeContext.now()
        startNewDayIfNeeded(now: now)
        debounceFlushTask?.cancel()
        debounceFlushTask = nil
        pendingIncrements = 0
        localCount = 0
        activeCommitCount += 1

        let previousTask = inFlightCommitTask
        let eng = engine
        let key = countKey
        let store = collectionStore

        inFlightCommitTask = Task { @MainActor in
            await previousTask?.value
            await Task.detached(priority: .userInitiated) {
                try? eng.resetAdhkarProgress(dhikrKey: key, time: now)
            }.value
            activeCommitCount = max(0, activeCommitCount - 1)
            store.loadAdhkarDailySummary(at: LocalTimeContext.now())
            if key == countKey && pendingIncrements == 0 && activeCommitCount == 0 {
                localCount = Int(store.completedCount(for: key))
            }
        }

        #if os(iOS)
        BayaanHaptics.impact(.medium)
        #endif
    }
}

/// Exact open-top Feather `check-circle` icon (`viewBox="0 0 24 24"`, `strokeWidth=2`, round cap/join)
/// matching `origin/develop/components/adhkar/TasbeehCounter.tsx:134-138`.
private struct FeatherCheckCircleIconView: View {
    let size: CGFloat
    let color: Color

    private static let arcPath = SVGPathParser.parse("M22 11.08 V12 a10 10 0 1 1 -5.93 -9.14")
    private static let checkPath = SVGPathParser.parse("M22 4 L12 14.01 L9 11.01")

    var body: some View {
        let strokeWidth = max(1.0, 2.0 * (size / 24.0))
        ZStack {
            BayaanIconLayerShape(normalizedPath: Self.arcPath)
                .stroke(color, style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round))
            BayaanIconLayerShape(normalizedPath: Self.checkPath)
                .stroke(color, style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
