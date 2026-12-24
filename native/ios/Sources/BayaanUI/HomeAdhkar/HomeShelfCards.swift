import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Pure UIKit System Share Presenter (Zero PHPhotoLibrary)

@MainActor
public enum BayaanSystemSharePresenter {
    public static func present(items: [Any]) {
        guard !items.isEmpty else { return }
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        let keyWindow = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
        guard var presenter = keyWindow?.rootViewController else { return }
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed {
            presenter = presented
        }

        let activityVC = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: presenter.view.bounds.midX,
                y: presenter.view.bounds.midY,
                width: 1,
                height: 1
            )
            popover.permittedArrowDirections = []
        }
        presenter.present(activityVC, animated: true)
        #endif
    }

    public static func presentURL(_ urlString: String, title: String? = nil) {
        var items: [Any] = []
        if let title, !title.isEmpty {
            items.append(title)
        }
        if let url = URL(string: urlString) {
            items.append(url)
        } else {
            items.append(urlString)
        }
        present(items: items)
    }
}

// MARK: - Animated Now-Playing Bars (`components/NowPlayingIndicator.tsx` 1:1)

public struct HomeNowPlayingBarsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let size: CGFloat
    public let color: Color
    public let isPlaying: Bool
    public let isScreenActive: Bool

    public init(
        size: CGFloat = 12,
        color: Color,
        isPlaying: Bool = true,
        isScreenActive: Bool = true
    ) {
        self.size = size
        self.color = color
        self.isPlaying = isPlaying
        self.isScreenActive = isScreenActive
    }

    private static let stillScales: [CGFloat] = [0.45, 0.85, 0.60]
    private static let phaseOffsets: [Double] = [0.0, 0.18, 0.36]

    public var body: some View {
        let shouldAnimate = isPlaying && isScreenActive && !reduceMotion
        let barWidth = max(1.8, size * 0.22)
        let gap = max(1.2, size * 0.14)

        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldAnimate)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: gap) {
                ForEach(0..<3, id: \.self) { index in
                    let scale: CGFloat = {
                        if !shouldAnimate {
                            return Self.stillScales[index]
                        }
                        let phase = (t / 0.42 + Self.phaseOffsets[index]).truncatingRemainder(dividingBy: 1.0)
                        let wave = 0.5 - 0.5 * cos(phase * .pi * 2.0)
                        return 0.25 + CGFloat(wave) * 0.75
                    }()
                    RoundedRectangle(cornerRadius: barWidth * 0.5, style: .continuous)
                        .fill(color)
                        .frame(width: barWidth, height: max(2, size * scale))
                }
            }
            .frame(width: size, height: size, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Follow-Along Badge (`BrowseReciterCard.tsx` / `CircularReciterCard.tsx`)

public struct HomeFollowAlongBadgeView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let onDarkImage: Bool
    public let engine: (any BayaanEngineProtocol)?

    public init(onDarkImage: Bool = false, engine: (any BayaanEngineProtocol)? = nil) {
        self.onDarkImage = onDarkImage
        self.engine = engine
    }

    static func label(engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        BayaanLocalizedText.t(
            engine,
            "collection:followAlongBadge",
            language: language,
            en: "Follow Along",
            ar: "المتابعة مع التلاوة"
        )
    }

    public var body: some View {
        let fg: Color = onDarkImage ? Color.white.opacity(0.92) : theme.textSecondary
        let label = Self.label(engine: engine, language: language)
        HStack(spacing: BayaanScale.ms(3)) {
            BayaanIconView(.locate, size: BayaanScale.ms(9), color: fg)
            Text(label)
                .font(BayaanFont.ui(size: BayaanScale.ms(8), weight: .medium, language: language))
                .foregroundStyle(fg)
                .lineLimit(1)
                .minimumScaleFactor(0.70)
                .allowsTightening(true)
        }
        .padding(.horizontal, BayaanScale.ms(6))
        .padding(.vertical, BayaanScale.ms(2))
        .background(
            onDarkImage ? Color.white.opacity(0.18) : theme.text.opacity(0.06),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous)
        )
    }
}

// MARK: - Self-Contained Reciter Portrait View (Zero Coupling to Sibling Files)

public struct HomeReciterPortraitView: View {
    @Environment(\.bayaanTheme) private var theme

    public let reciterId: String?
    public let slug: String?
    public let name: String?
    public let imageUrl: String?
    public let maxPixelSize: Int
    public let isUploadPlaceholder: Bool

    @State private var bundledImage: BayaanPlatformImage?

    public init(
        reciterId: String? = nil,
        slug: String? = nil,
        name: String? = nil,
        imageUrl: String? = nil,
        maxPixelSize: Int = 360,
        isUploadPlaceholder: Bool = false
    ) {
        self.reciterId = reciterId
        self.slug = slug
        self.name = name
        self.imageUrl = imageUrl
        self.maxPixelSize = maxPixelSize
        self.isUploadPlaceholder = isUploadPlaceholder
        let cached = BayaanAssetResolver.shared.cachedReciterPortrait(
            slug: slug,
            id: reciterId,
            name: name,
            maxPixelSize: maxPixelSize
        )
        self._bundledImage = State(initialValue: cached)
    }

    private var lookupKey: String {
        "\(slug ?? "")|\(reciterId ?? "")|\(name ?? "")|\(maxPixelSize)"
    }

    /// The catalogue's photo. It wins over the bundled one (`ReciterImage.tsx`).
    static func catalogPhotoURL(_ imageUrl: String?) -> URL? {
        guard let imageUrl, !imageUrl.isEmpty else { return nil }
        return URL(string: imageUrl)
    }

    public var body: some View {
        ZStack {
            theme.text.opacity(theme.isDarkMode ? 0.08 : 0.06)

            if let url = Self.catalogPhotoURL(imageUrl) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case let .success(image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        bundledPhotoOrIcon
                    }
                }
            } else {
                bundledPhotoOrIcon
            }
        }
        .clipped()
        .task(id: lookupKey) {
            guard !isUploadPlaceholder else { return }
            if let cached = BayaanAssetResolver.shared.cachedReciterPortrait(
                slug: slug,
                id: reciterId,
                name: name,
                maxPixelSize: maxPixelSize
            ) {
                bundledImage = cached
                return
            }
            bundledImage = await BayaanAssetResolver.shared.loadReciterPortraitAsync(
                slug: slug,
                id: reciterId,
                name: name,
                maxPixelSize: maxPixelSize
            )
        }
    }

    @ViewBuilder
    private var bundledPhotoOrIcon: some View {
        if let bundledImage {
            #if os(iOS)
            Image(uiImage: bundledImage)
                .resizable()
                .scaledToFill()
            #elseif os(macOS)
            Image(nsImage: bundledImage)
                .resizable()
                .scaledToFill()
            #endif
        } else {
            placeholderIcon
        }
    }

    private var placeholderIcon: some View {
        Image(systemName: isUploadPlaceholder ? "waveform" : "person.fill")
            .font(.system(size: BayaanScale.ms(22), weight: .medium))
            .foregroundStyle(theme.text.opacity(0.32))
    }
}

// MARK: - Recent Card Text

enum HomeRecentCardText {
    /// The player saves the names it showed for every track, in the language of that moment. They
    /// are the real names of an upload, but only the last resort for a catalogue recitation.
    static func reciterName(
        for entry: ListeningHistoryRecord,
        reciter: CatalogReciter?,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        let saved = nonEmpty(entry.artistOverride)
        let current = reciter.map { reciter in
            engine.map { M5Formatting.reciterDisplayName(reciter, engine: $0, language: language) }
                ?? M5Formatting.reciterDisplayName(reciter, language: language)
        }
        if isUpload(entry) {
            return saved ?? current ?? BayaanLocalizedText.t(
                engine,
                "home:home.myRecitations",
                language: language,
                en: "My Recitations",
                ar: "تلاواتي"
            )
        }
        return current ?? saved ?? BayaanLocalizedText.t(
            engine,
            "common:terms.reciter",
            language: language,
            en: "Reciter",
            ar: "القارئ"
        )
    }

    /// `surahName` is in the current language. `uploadTitle` names an upload that has no saved title.
    static func surahTitle(
        for entry: ListeningHistoryRecord,
        surahName: String,
        uploadTitle: String? = nil
    ) -> String {
        let saved = nonEmpty(entry.titleOverride)
        if isUpload(entry) {
            return saved ?? uploadTitle ?? surahName
        }
        return entry.surahNumber == nil ? (saved ?? surahName) : surahName
    }

    /// The saved duration can be a guess, so it only stands in until the player knows the real one.
    static func durationMs(live: UInt64?, saved: UInt64) -> UInt64 {
        guard let live, live > 0 else { return saved }
        return live
    }

    /// Rust words the remaining time in English ("12m"). Anything else, such as the dash for an
    /// unknown duration, is returned as it is.
    static func remainingTime(
        _ label: String,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        guard let engine, let unit = label.last, let value = Int64(label.dropLast()) else { return label }
        let number = engine.formatNumber(value)
        let key: String
        let arabic: String
        switch unit {
        case "s": (key, arabic) = ("home:duration.seconds", "\(number) ث")
        case "m": (key, arabic) = ("home:duration.minutes", "\(number) د")
        case "h": (key, arabic) = ("home:duration.hours", "\(number) س")
        default: return label
        }
        return BayaanLocalizedText.tWith(
            engine,
            key,
            params: [TranslationParam(key: "value", value: number)],
            language: language,
            en: "\(number)\(unit)",
            ar: arabic
        )
    }

    static func isUpload(_ entry: ListeningHistoryRecord) -> Bool {
        entry.isUserUpload || nonEmpty(entry.userRecitationId) != nil
    }

    private static func nonEmpty(_ text: String?) -> String? {
        text.flatMap { $0.isEmpty ? nil : $0 }
    }
}

// MARK: - Card Long Press

/// Without an action there is no gesture, so that a context menu gets the press to itself.
private struct HomeCardLongPressModifier: ViewModifier {
    let action: (() -> Void)?

    func body(content: Content) -> some View {
        if let action {
            content.onLongPressGesture(minimumDuration: 0.42) {
                #if os(iOS)
                BayaanHaptics.impact(.light)
                #endif
                action()
            }
        } else {
            content
        }
    }
}

// MARK: - Recent Reciter Card (`components/cards/RecentReciterCard.tsx` + `recentCardStyles.ts`)

/// One VoiceOver element for the card. Activating it plays or pauses; the photo's own tap and the
/// options are named actions.
private struct HomeRecentCardAccessibility: ViewModifier {
    @Environment(\.bayaanLanguage) private var language

    let label: String
    let remaining: String
    let isPlaying: Bool
    let engine: (any BayaanEngineProtocol)?
    let onPress: () -> Void
    let onOpenReciter: (() -> Void)?
    let onShowOptions: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityValue(Text(verbatim: remaining))
            .accessibilityHint(Text(verbatim: playbackHint))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onPress() }
            .accessibilityActions { namedActions }
    }

    @ViewBuilder
    private var namedActions: some View {
        if let onOpenReciter {
            Button(action: onOpenReciter) {
                Text(verbatim: BayaanLocalizedText.t(
                    engine,
                    "sheets:homeCardOptions.goToReciter",
                    language: language,
                    en: "Go to reciter",
                    ar: "الانتقال إلى القارئ"
                ))
            }
        }
        if let onShowOptions {
            Button(action: onShowOptions) {
                Text(verbatim: BayaanLocalizedText.t(
                    engine,
                    "home:surahItem.moreOptions",
                    language: language,
                    en: "More options",
                    ar: "خيارات إضافية"
                ))
            }
        }
    }

    private var playbackHint: String {
        isPlaying
            ? BayaanLocalizedText.t(engine, "common:actions.pause", language: language, en: "Pause", ar: "إيقاف مؤقت")
            : BayaanLocalizedText.t(engine, "common:actions.play", language: language, en: "Play", ar: "تشغيل")
    }
}

/// An observer on the playback clock, kept with the clock it was added to: a card loses its
/// `timeClock` in the same update that makes it stop being the current one.
@MainActor
struct HomeClockAttachment {
    let clock: PlaybackTimeClock
    private let token: UUID

    init(to clock: PlaybackTimeClock, observer: @escaping @MainActor (UInt64, UInt64) -> Void) {
        self.clock = clock
        token = clock.addObserver(observer)
    }

    func detach() {
        clock.removeObserver(token)
    }
}

public struct HomeRecentReciterCardView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanZoomNamespace) private var zoomNamespace

    public let entry: ListeningHistoryRecord
    public let reciter: CatalogReciter?
    public let surahName: String
    public let remainingLabel: String
    public let progressFraction: Double
    public let isCurrentTrack: Bool
    public let isPlaying: Bool
    public let isScreenActive: Bool
    public let tabletLayout: IpadShelfLayoutModel?
    public let engine: (any BayaanEngineProtocol)?
    public let zoomSourceID: String?
    public let timeClock: PlaybackTimeClock?
    public let onPress: () -> Void
    public let onArtworkPress: (() -> Void)?
    public let onLongPress: (() -> Void)?

    @State private var livePositionMs: UInt64?
    @State private var liveDurationMs: UInt64?
    @State private var clockAttachment: HomeClockAttachment?

    public init(
        entry: ListeningHistoryRecord,
        reciter: CatalogReciter?,
        surahName: String,
        remainingLabel: String,
        progressFraction: Double,
        isCurrentTrack: Bool,
        isPlaying: Bool,
        isScreenActive: Bool = true,
        tabletLayout: IpadShelfLayoutModel? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        zoomSourceID: String? = nil,
        timeClock: PlaybackTimeClock? = nil,
        onPress: @escaping () -> Void,
        onArtworkPress: (() -> Void)? = nil,
        onLongPress: (() -> Void)? = nil
    ) {
        self.entry = entry
        self.reciter = reciter
        self.surahName = surahName
        self.remainingLabel = remainingLabel
        self.progressFraction = progressFraction
        self.isCurrentTrack = isCurrentTrack
        self.isPlaying = isPlaying
        self.isScreenActive = isScreenActive
        self.tabletLayout = tabletLayout
        self.engine = engine
        self.zoomSourceID = zoomSourceID
        self.timeClock = timeClock
        self.onPress = onPress
        self.onArtworkPress = onArtworkPress
        self.onLongPress = onLongPress
    }

    private var cardWidth: CGFloat {
        if let tabletLayout, tabletLayout.cardWidth > 0 {
            return CGFloat(tabletLayout.cardWidth)
        }
        return BayaanScale.ms(120)
    }

    private var displayReciterName: String {
        HomeRecentCardText.reciterName(for: entry, reciter: reciter, engine: engine, language: language)
    }

    private var displaySurahTitle: String {
        HomeRecentCardText.surahTitle(for: entry, surahName: surahName)
    }

    /// Position and duration of the playing track, or nil when the card shows the saved ones.
    private var livePlayback: (positionMs: UInt64, durationMs: UInt64)? {
        guard isCurrentTrack, let livePositionMs else { return nil }
        let durationMs = HomeRecentCardText.durationMs(live: liveDurationMs, saved: entry.durationMs)
        return durationMs > 0 ? (positionMs: livePositionMs, durationMs: durationMs) : nil
    }

    private var effectiveProgressFraction: Double {
        guard let live = livePlayback else { return progressFraction }
        return min(1.0, Double(live.positionMs) / Double(live.durationMs))
    }

    private var effectiveRemainingLabel: String {
        HomeRecentCardText.remainingTime(rustRemainingLabel, engine: engine, language: language)
    }

    private var rustRemainingLabel: String {
        guard let live = livePlayback, let engine else { return remainingLabel }
        let durSec = Double(live.durationMs) / 1000.0
        let posSec = Double(live.positionMs) / 1000.0
        return engine.formatRemainingTime(
            remainingSeconds: max(0, durSec - posSec),
            effectiveDurationSeconds: durSec
        )
    }

    public var body: some View {
        let padding = BayaanScale.ms(6)
        let innerWidth = max(40, cardWidth - padding * 2)
        let clampedProgress = min(1.0, max(0.0, effectiveProgressFraction))
        let displayRemaining = effectiveRemainingLabel
        let radius = BayaanScale.ms(14)

        VStack(alignment: .leading, spacing: 0) {
            HomeReciterPortraitView(
                reciterId: reciter?.id ?? entry.reciterId,
                slug: reciter?.slug,
                name: reciter?.name ?? entry.artistOverride,
                imageUrl: reciter?.imageUrl,
                maxPixelSize: 320,
                isUploadPlaceholder: entry.isUserUpload && reciter == nil
            )
            .frame(width: innerWidth, height: innerWidth)
            .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous))
            .bayaanZoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: BayaanScale.ms(8))
            .contentShape(RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous))
            .onTapGesture {
                if let onArtworkPress {
                    onArtworkPress()
                } else {
                    onPress()
                }
            }

            Text(displayReciterName)
                .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .semibold, language: language))
                .tracking(BayaanTypographyRegistry.safeTracking(-0.3, for: language))
                .foregroundStyle(theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.80)
                .padding(.top, BayaanScale.ms(4))
                .padding(.bottom, BayaanScale.ms(4))

            // Distinct rounded `playbackZone` container (`recentCardStyles.ts:50-92`)
            VStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
                Text(displaySurahTitle)
                    .font(BayaanFont.ui(size: BayaanScale.ms(9.5), weight: .medium, language: language))
                    .tracking(BayaanTypographyRegistry.safeTracking(-0.2, for: language))
                    .foregroundStyle(theme.text.opacity(0.70))
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)

                HStack(spacing: BayaanScale.ms(4)) {
                    Group {
                        if isCurrentTrack && isPlaying {
                            HomeNowPlayingBarsView(
                                size: BayaanScale.ms(10),
                                color: theme.text,
                                isPlaying: true,
                                isScreenActive: isScreenActive
                            )
                        } else {
                            BayaanIconView(
                                .play,
                                size: BayaanScale.ms(10),
                                color: theme.text
                            )
                        }
                    }
                    .frame(width: BayaanScale.ms(12), height: BayaanScale.ms(12))

                    GeometryReader { trackProxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(theme.text.opacity(0.08))
                            Capsule()
                                .fill(theme.text.opacity(0.35))
                                .frame(width: max(0, trackProxy.size.width * CGFloat(clampedProgress)))
                        }
                    }
                    .frame(height: BayaanScale.ms(4))

                    if !displayRemaining.isEmpty {
                        Text(displayRemaining)
                            .font(BayaanFont.ui(size: BayaanScale.ms(7.5), weight: .bold, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
            }
            .padding(.horizontal, BayaanScale.ms(6))
            .padding(.vertical, BayaanScale.ms(5))
            .background(
                theme.text.opacity(0.06),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous))
            .onTapGesture {
                onPress()
            }
        }
        .padding(padding)
        .frame(width: cardWidth, alignment: .leading)
        .m5GlassCard(
            cornerRadius: radius,
            fallbackFill: theme.text.opacity(0.04),
            fallbackBorder: theme.text.opacity(0.06),
            fallbackBorderWidth: 1
        )
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .modifier(HomeCardLongPressModifier(action: onLongPress))
        .onAppear {
            syncClockAttachment()
        }
        .onChange(of: isCurrentTrack) { _, _ in
            syncClockAttachment()
        }
        .onChange(of: isScreenActive) { _, _ in
            syncClockAttachment()
        }
        .onChange(of: isPlaying) { _, _ in
            if isCurrentTrack, let timeClock {
                livePositionMs = timeClock.positionMs
                if timeClock.durationMs > 0 {
                    liveDurationMs = timeClock.durationMs
                }
            }
        }
        .onDisappear {
            detachClock()
        }
        .modifier(
            HomeRecentCardAccessibility(
                label: "\(displayReciterName), \(displaySurahTitle)",
                remaining: displayRemaining,
                isPlaying: isCurrentTrack && isPlaying,
                engine: engine,
                onPress: onPress,
                onOpenReciter: onArtworkPress,
                onShowOptions: onLongPress
            )
        )
        .accessibilityIdentifier("home_recent_card_\(entry.id)")
    }

    private func syncClockAttachment() {
        guard isCurrentTrack, isScreenActive, let timeClock else {
            detachClock()
            if !isCurrentTrack {
                livePositionMs = nil
                liveDurationMs = nil
            }
            return
        }
        if timeClock.positionMs > 0 || timeClock.durationMs > 0 {
            livePositionMs = timeClock.positionMs
            if timeClock.durationMs > 0 {
                liveDurationMs = timeClock.durationMs
            }
        }
        if let clockAttachment {
            guard clockAttachment.clock !== timeClock else { return }
            clockAttachment.detach()
        }
        clockAttachment = HomeClockAttachment(to: timeClock) { posMs, durMs in
            let prevPos = livePositionMs ?? 0
            let delta = posMs >= prevPos ? (posMs - prevPos) : (prevPos - posMs)
            let durChanged = durMs > 0 && durMs != (liveDurationMs ?? 0)
            if livePositionMs == nil || delta >= 1000 || durChanged {
                livePositionMs = posMs
                if durMs > 0 {
                    liveDurationMs = durMs
                }
            }
        }
    }

    private func detachClock() {
        clockAttachment?.detach()
        clockAttachment = nil
    }
}

// MARK: - Adhkar Session Card in Continue Listening (`components/adhkar/AdhkarSessionCard.tsx` 1:1)

/// One zone of the card as a VoiceOver button, in place of the loose texts inside it.
private struct AdhkarSessionZoneAccessibility: ViewModifier {
    let label: String
    var hint = ""
    let identifier: String
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityHint(Text(verbatim: hint))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
            .accessibilityIdentifier(identifier)
    }
}

public struct AdhkarSessionCardView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanZoomNamespace) private var zoomNamespace

    public let session: AdhkarPlaybackSessionModel
    public let engine: any BayaanEngineProtocol
    public let isScreenActive: Bool
    public let tabletLayout: IpadShelfLayoutModel?
    public let zoomSourceID: String?
    public let onOpenSession: () -> Void
    public let onTogglePlayPause: () -> Void
    public let onLongPress: (() -> Void)?

    @State private var artwork: BayaanPlatformImage?

    public init(
        session: AdhkarPlaybackSessionModel,
        engine: any BayaanEngineProtocol,
        isScreenActive: Bool = true,
        tabletLayout: IpadShelfLayoutModel? = nil,
        zoomSourceID: String? = nil,
        onOpenSession: @escaping () -> Void,
        onTogglePlayPause: @escaping () -> Void,
        onLongPress: (() -> Void)? = nil
    ) {
        self.session = session
        self.engine = engine
        self.isScreenActive = isScreenActive
        self.tabletLayout = tabletLayout
        self.zoomSourceID = zoomSourceID
        self.onOpenSession = onOpenSession
        self.onTogglePlayPause = onTogglePlayPause
        self.onLongPress = onLongPress
    }

    private var cardWidth: CGFloat {
        if let tabletLayout, tabletLayout.cardWidth > 0 {
            return CGFloat(tabletLayout.cardWidth)
        }
        return BayaanScale.ms(120)
    }

    private var imageStem: String? {
        guard session.listId != "saved" else { return nil }
        if let set = engine.adhkarIllustrationForSuperCategory(session.listId) {
            return theme.isDarkMode ? set.darkKey : set.lightKey
        }
        return "\(session.listId)-\(theme.isDarkMode ? "dark" : "light")"
    }

    private var openHint: String {
        BayaanLocalizedText.t(
            engine,
            "home:adhkar.openPlaying",
            language: language,
            en: "Open the playing dhikr",
            ar: "فتح الذكر قيد التشغيل"
        )
    }

    private func toggleLabel(isActive: Bool) -> String {
        isActive
            ? BayaanLocalizedText.t(engine, "home:adhkar.pause", language: language, en: "Pause adhkar", ar: "إيقاف الأذكار مؤقتًا")
            : BayaanLocalizedText.t(engine, "home:adhkar.play", language: language, en: "Play adhkar", ar: "تشغيل الأذكار")
    }

    public var body: some View {
        let padding = BayaanScale.ms(6)
        let innerWidth = max(40, cardWidth - padding * 2)
        let radius = BayaanScale.ms(14)
        let total = max(1, session.items.count)
        let currentOneBased = min(total, Int(session.index) + 1)
        let progress = Double(currentOneBased) / Double(total)
        let leftCount = max(0, total - currentOneBased)
        let positionText = BayaanLocalizedText.tWith(
            engine,
            "home:adhkar.dhikrPosition",
            params: [
                TranslationParam(key: "current", value: engine.formatNumber(Int64(currentOneBased))),
                TranslationParam(key: "total", value: engine.formatNumber(Int64(total))),
            ],
            language: language,
            en: "Dhikr \(currentOneBased) of \(total)",
            ar: "الذكر \(currentOneBased) من \(total)"
        )
        let remainingText = BayaanLocalizedText.tPlural(
            engine,
            "home:adhkar.remaining",
            count: Int64(leftCount),
            params: [TranslationParam(key: "count", value: engine.formatNumber(Int64(leftCount)))],
            language: language,
            en: "\(leftCount) left",
            ar: leftCount == 0 ? "لم يبقَ شيء" : "بقي \(leftCount)"
        )
        let isActive = session.status == .playing || session.status == .loading

        VStack(alignment: .leading, spacing: 0) {
            // Body: image and title open the playing dhikr (`AdhkarSessionCard.tsx:124-142`)
            VStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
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
                            .font(.system(size: BayaanScale.ms(26), weight: .semibold))
                            .foregroundStyle(theme.textSecondary)
                    }
                }
                .frame(width: innerWidth, height: innerWidth)
                .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous))

                Text(session.listTitle)
                    .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .semibold, language: language))
                    .tracking(BayaanTypographyRegistry.safeTracking(-0.3, for: language))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                onOpenSession()
            }
            .modifier(
                AdhkarSessionZoneAccessibility(
                    label: "\(session.listTitle), \(positionText)",
                    hint: openHint,
                    identifier: "home_adhkar_session_open",
                    action: onOpenSession
                )
            )
            .padding(.bottom, BayaanScale.ms(4))

            // Distinct rounded `playbackZone` container matching `recentCardStyles.ts:50-92`
            VStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
                HStack(spacing: BayaanScale.ms(4)) {
                    Text(positionText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(9.5), weight: .medium, language: language))
                        .tracking(BayaanTypographyRegistry.safeTracking(-0.2, for: language))
                        .foregroundStyle(theme.text.opacity(0.70))
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    if isActive {
                        HomeNowPlayingBarsView(
                            size: BayaanScale.ms(10),
                            color: theme.text,
                            isPlaying: true,
                            isScreenActive: isScreenActive
                        )
                        .frame(width: BayaanScale.ms(12), height: BayaanScale.ms(12))
                    }
                }

                HStack(spacing: BayaanScale.ms(4)) {
                    BayaanIconView(
                        isActive ? .pause : .play,
                        size: BayaanScale.ms(10),
                        color: theme.text
                    )
                    .frame(width: BayaanScale.ms(12), height: BayaanScale.ms(12))

                    GeometryReader { trackProxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(theme.text.opacity(0.08))
                            Capsule()
                                .fill(theme.text.opacity(0.35))
                                .frame(width: max(0, trackProxy.size.width * CGFloat(progress)))
                        }
                    }
                    .frame(height: BayaanScale.ms(4))

                    Text(remainingText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(7.5), weight: .bold, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .environment(\.layoutDirection, .leftToRight)
            }
            .padding(.horizontal, BayaanScale.ms(6))
            .padding(.vertical, BayaanScale.ms(5))
            .background(
                theme.text.opacity(0.06),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous))
            .onTapGesture {
                onTogglePlayPause()
            }
            .modifier(
                AdhkarSessionZoneAccessibility(
                    label: toggleLabel(isActive: isActive),
                    identifier: "home_adhkar_session_toggle",
                    action: onTogglePlayPause
                )
            )
        }
        .padding(padding)
        .frame(width: cardWidth, alignment: .leading)
        .m5GlassCard(
            cornerRadius: radius,
            fallbackFill: theme.text.opacity(0.04),
            fallbackBorder: theme.text.opacity(0.06),
            fallbackBorderWidth: 1
        )
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .bayaanZoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: radius)
        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .modifier(HomeCardLongPressModifier(action: onLongPress))
        .task(id: imageStem ?? "none") {
            guard let stem = imageStem else {
                artwork = nil
                return
            }
            artwork = await BayaanAssetResolver.shared.loadAdhkarImageAsync(named: stem, maxPixelSize: 360)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_adhkar_session_card")
    }
}

// MARK: - Browse / Featured Reciter Card (`components/cards/BrowseReciterCard.tsx` 1:1)

public struct HomeBrowseReciterCardView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanZoomNamespace) private var zoomNamespace
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public let reciter: CatalogReciter
    public let isFeatured: Bool
    public let tabletLayout: IpadShelfLayoutModel?
    public let engine: (any BayaanEngineProtocol)?
    public let zoomSourceID: String?
    public let onPress: () -> Void
    public let onLongPress: (() -> Void)?

    @State private var lastLongPressUptimeNs: UInt64 = 0

    public init(
        reciter: CatalogReciter,
        isFeatured: Bool = false,
        tabletLayout: IpadShelfLayoutModel? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        zoomSourceID: String? = nil,
        onPress: @escaping () -> Void,
        onLongPress: (() -> Void)? = nil
    ) {
        self.reciter = reciter
        self.isFeatured = isFeatured
        self.tabletLayout = tabletLayout
        self.engine = engine
        self.zoomSourceID = zoomSourceID
        self.onPress = onPress
        self.onLongPress = onLongPress
    }

    private var cardSize: CGSize {
        let phoneW: CGFloat = isFeatured ? BayaanScale.ms(140) : BayaanScale.ms(120)
        let phoneH: CGFloat = isFeatured ? BayaanScale.ms(160) : BayaanScale.ms(140)
        return HomeShelfSizing.cardSize(tabletLayout: tabletLayout, phoneWidth: phoneW, phoneHeight: phoneH)
    }

    private var displayName: String {
        if language == .ar, let ar = reciter.nameArabic, !ar.isEmpty {
            return ar
        }
        return reciter.name
    }

    private var rewayatSubtitle: String {
        M5Formatting.browseReciterCardSubtitle(reciter, engine: engine, language: language)
    }

    /// What the card shows under the name.
    private var spokenDetails: String {
        var parts = [rewayatSubtitle]
        if reciter.hasFollowAlongTimestamps {
            parts.append(HomeFollowAlongBadgeView.label(engine: engine, language: language))
        }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    public var body: some View {
        let size = cardSize
        let radius = BayaanScale.ms(14)
        let captionHeight: CGFloat = BayaanScale.isTablet ? 46 : BayaanScale.ms(40)
        let imageHeight = max(60, size.height - captionHeight)

        VStack(alignment: .leading, spacing: 0) {
            HomeReciterPortraitView(
                reciterId: reciter.id,
                slug: reciter.slug,
                name: reciter.name,
                imageUrl: reciter.imageUrl,
                maxPixelSize: 380
            )
            .frame(width: size.width, height: imageHeight)
            .clipped()

            VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                Text(displayName)
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(11),
                        weight: .semibold,
                        language: language
                    ))
                    .tracking(BayaanTypographyRegistry.safeTracking(-0.2, for: language))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)

                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: BayaanScale.ms(3)) {
                        if !rewayatSubtitle.isEmpty {
                            Text(rewayatSubtitle)
                                .font(BayaanFont.ui(
                                    size: BayaanScale.ms(9),
                                    weight: .regular,
                                    language: language
                                ))
                                .foregroundStyle(theme.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.80)
                        }

                        if reciter.hasFollowAlongTimestamps {
                            HomeFollowAlongBadgeView(onDarkImage: false, engine: engine)
                                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        }
                    }
                } else {
                    HStack(spacing: BayaanScale.ms(4)) {
                        if !rewayatSubtitle.isEmpty {
                            Text(rewayatSubtitle)
                                .font(BayaanFont.ui(
                                    size: BayaanScale.ms(9),
                                    weight: .regular,
                                    language: language
                                ))
                                .foregroundStyle(theme.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.80)
                        }

                        if reciter.hasFollowAlongTimestamps {
                            HomeFollowAlongBadgeView(onDarkImage: false, engine: engine)
                                .layoutPriority(1)
                        }
                    }
                }
            }
            .padding(.horizontal, BayaanScale.ms(8))
            .padding(.vertical, BayaanScale.ms(5))
            .frame(maxWidth: .infinity, minHeight: captionHeight, alignment: .leading)
        }
        .frame(minWidth: size.width, maxWidth: size.width, minHeight: size.height, alignment: .top)
        .background(
            theme.text.opacity(0.04),
            in: RoundedRectangle(cornerRadius: radius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .bayaanZoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: radius)
        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .onTapGesture {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now &- lastLongPressUptimeNs >= 350_000_000 else { return }
            onPress()
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.42).onEnded { _ in
                lastLongPressUptimeNs = DispatchTime.now().uptimeNanoseconds
                #if os(iOS)
                BayaanHaptics.impact(.light)
                #endif
                onLongPress?()
            },
            including: onLongPress == nil ? .subviews : .all
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(displayName)
        .accessibilityValue(Text(verbatim: spokenDetails))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("home_reciter_card_\(reciter.id)")
    }
}

// MARK: - Circular Reciter Card (`components/cards/CircularReciterCard.tsx` 1:1)

public struct HomeCircularReciterCardView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanZoomNamespace) private var zoomNamespace

    public let reciter: CatalogReciter
    public let tabletLayout: IpadShelfLayoutModel?
    public let engine: (any BayaanEngineProtocol)?
    public let zoomSourceID: String?
    public let onPress: () -> Void
    public let onLongPress: (() -> Void)?

    @State private var lastLongPressUptimeNs: UInt64 = 0

    public init(
        reciter: CatalogReciter,
        tabletLayout: IpadShelfLayoutModel? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        zoomSourceID: String? = nil,
        onPress: @escaping () -> Void,
        onLongPress: (() -> Void)? = nil
    ) {
        self.reciter = reciter
        self.tabletLayout = tabletLayout
        self.engine = engine
        self.zoomSourceID = zoomSourceID
        self.onPress = onPress
        self.onLongPress = onLongPress
    }

    private var columnWidth: CGFloat {
        if let tabletLayout, tabletLayout.avatarWidth > 0 {
            return CGFloat(tabletLayout.avatarWidth)
        }
        return BayaanScale.ms(74)
    }

    private var avatarDiameter: CGFloat {
        if let tabletLayout, tabletLayout.avatarWidth > 0 {
            return max(BayaanScale.ms(64), CGFloat(tabletLayout.avatarWidth) - BayaanScale.ms(6))
        }
        return BayaanScale.ms(64)
    }

    private var displayName: String {
        if language == .ar, let ar = reciter.nameArabic, !ar.isEmpty {
            return ar
        }
        return reciter.name
    }

    public var body: some View {
        let reciterRoleLabel = BayaanLocalizedText.t(
            engine,
            "common:terms.reciter",
            language: language,
            en: "Reciter",
            ar: "القارئ"
        )
        // What the card shows under the name.
        let spokenDetail: String = reciter.hasFollowAlongTimestamps
            ? HomeFollowAlongBadgeView.label(engine: engine, language: language)
            : reciterRoleLabel
        VStack(spacing: BayaanScale.ms(6)) {
            HomeReciterPortraitView(
                reciterId: reciter.id,
                slug: reciter.slug,
                name: reciter.name,
                imageUrl: reciter.imageUrl,
                maxPixelSize: 280
            )
            .frame(width: avatarDiameter, height: avatarDiameter)
            .clipShape(Circle())
            .overlay(
                Circle()
                    .strokeBorder(theme.text.opacity(0.06), lineWidth: 1.5)
            )

            VStack(spacing: BayaanScale.ms(2)) {
                Text(displayName)
                    .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .medium, language: language))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: columnWidth)

                if reciter.hasFollowAlongTimestamps {
                    HomeFollowAlongBadgeView(onDarkImage: false, engine: engine)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .frame(maxWidth: columnWidth)
                } else {
                    Text(reciterRoleLabel)
                        .font(BayaanFont.ui(size: BayaanScale.ms(8.5), weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: columnWidth)
                }
            }
            .frame(maxWidth: columnWidth)
        }
        .frame(width: columnWidth)
        .bayaanZoomSource(id: zoomSourceID, in: zoomNamespace)
        .contentShape(Rectangle())
        .onTapGesture {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now &- lastLongPressUptimeNs >= 350_000_000 else { return }
            onPress()
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.42).onEnded { _ in
                lastLongPressUptimeNs = DispatchTime.now().uptimeNanoseconds
                #if os(iOS)
                BayaanHaptics.impact(.light)
                #endif
                onLongPress?()
            },
            including: onLongPress == nil ? .subviews : .all
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(displayName)
        .accessibilityValue(Text(verbatim: spokenDetail))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("home_circular_reciter_\(reciter.id)")
    }
}

// MARK: - Playlist Card (`components/cards/PlaylistCard.tsx` 1:1)

public struct HomePlaylistCardView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanZoomNamespace) private var zoomNamespace

    public let playlist: UserPlaylistRecord
    public let tabletLayout: IpadShelfLayoutModel?
    public let engine: (any BayaanEngineProtocol)?
    public let zoomSourceID: String?
    public let onPress: () -> Void

    public init(
        playlist: UserPlaylistRecord,
        tabletLayout: IpadShelfLayoutModel? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        zoomSourceID: String? = nil,
        onPress: @escaping () -> Void
    ) {
        self.playlist = playlist
        self.tabletLayout = tabletLayout
        self.engine = engine
        self.zoomSourceID = zoomSourceID
        self.onPress = onPress
    }

    private var sideLength: CGFloat {
        if let tabletLayout, tabletLayout.cardWidth > 0 {
            return CGFloat(tabletLayout.cardWidth)
        }
        return BayaanScale.ms(110)
    }

    public var body: some View {
        let accent = Color(bayaanHex: playlist.color.isEmpty ? "#6366F1" : playlist.color)
        let radius = BayaanScale.ms(14)
        let count = Int(playlist.itemCount)
        let formattedCount = engine?.formatNumber(Int64(count)) ?? "\(count)"
        let countLabel = BayaanLocalizedText.tPlural(
            engine,
            "common:counts.surahs",
            count: Int64(count),
            params: [TranslationParam(key: "count", value: formattedCount)],
            language: language,
            en: count == 1 ? "1 surah" : "\(count) surahs",
            ar: count == 0 ? "لا توجد سور" : (count == 1 ? "سورة واحدة" : (count == 2 ? "سورتان" : "\(count) سورة"))
        )

        Button(action: onPress) {
            ZStack(alignment: .bottomLeading) {
                accent.opacity(0.06)

                LinearGradient(
                    colors: [.clear, accent.opacity(0.10)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 0) {
                    ZStack {
                        Circle()
                            .fill(accent.opacity(0.14))
                            .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                        BayaanIconView(.playlist, size: BayaanScale.ms(17), color: accent)
                    }

                    Spacer(minLength: BayaanScale.ms(8))

                    Text(playlist.name)
                        .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)

                    Text(countLabel)
                        .font(BayaanFont.ui(size: BayaanScale.ms(8.5), weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                        .padding(.top, BayaanScale.ms(1))
                }
                .padding(BayaanScale.ms(10))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(width: sideLength, height: sideLength)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(accent.opacity(0.10), lineWidth: 1)
            )
            .bayaanZoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: radius)
        }
        .buttonStyle(BayaanHomeHeroPressStyle())
        .accessibilityLabel("\(playlist.name), \(countLabel)")
        .accessibilityIdentifier("home_playlist_card_\(playlist.id)")
    }
}

// MARK: - Rewayat Card (`components/cards/RewayatCard.tsx` 1:1)

public struct HomeRewayatCardView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanZoomNamespace) private var zoomNamespace

    public let rewayah: HomeRewayahCardModel
    public let tabletLayout: IpadShelfLayoutModel?
    public let engine: (any BayaanEngineProtocol)?
    public let zoomSourceID: String?
    public let onPress: () -> Void

    public init(
        rewayah: HomeRewayahCardModel,
        tabletLayout: IpadShelfLayoutModel? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        zoomSourceID: String? = nil,
        onPress: @escaping () -> Void
    ) {
        self.rewayah = rewayah
        self.tabletLayout = tabletLayout
        self.engine = engine
        self.zoomSourceID = zoomSourceID
        self.onPress = onPress
    }

    private var cardSize: CGSize {
        HomeShelfSizing.cardSize(
            tabletLayout: tabletLayout,
            phoneWidth: BayaanScale.ms(130),
            phoneHeight: BayaanScale.ms(110)
        )
    }

    private func localizedTeacherLabel() -> String {
        let lower = rewayah.teacher.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let peopleKey: (key: String, ar: String)? = {
            if lower.contains("nafi") { return ("nafi", "نافع") }
            if lower.contains("kathir") || lower.contains("katheer") { return ("ibnKathir", "ابن كثير") }
            if lower.contains("abu amr") || lower.contains("abi amr") { return ("abuAmr", "أبو عمرو") }
            if lower.contains("amir") || lower.contains("amer") { return ("ibnAmir", "ابن عامر") }
            if lower.contains("asim") || lower.contains("assem") { return ("asim", "عاصم") }
            if lower.contains("hamza") { return ("hamzah", "حمزة") }
            if lower.contains("kisa") { return ("kisai", "الكسائي") }
            if lower.contains("jafar") || lower.contains("ja'far") { return ("abuJafar", "أبو جعفر") }
            if lower.contains("yaqub") || lower.contains("ya'qub") || lower.contains("yakoob") { return ("yaqub", "يعقوب") }
            if lower.contains("khalaf") { return ("khalafAlBazzar", "خلف البزار") }
            return nil
        }()
        if let match = peopleKey {
            return BayaanLocalizedText.t(
                engine,
                "content:rewayat.people.\(match.key)",
                language: language,
                en: rewayah.teacher,
                ar: match.ar
            )
        }
        return rewayah.teacher
    }

    private func localizedDisplayName() -> String {
        if let engine {
            return M5Formatting.localizedRewayahName(
                slug: rewayah.slug,
                fallback: rewayah.displayName,
                engine: engine,
                language: language
            )
        }
        return M5Formatting.localizedRewayahName(
            slug: rewayah.slug,
            fallback: rewayah.displayName,
            optionalEngine: nil,
            language: language
        )
    }

    public var body: some View {
        let size = cardSize
        let radius = BayaanScale.ms(14)
        let count = Int(rewayah.reciterCount)
        let formattedCount = engine?.formatNumber(Int64(count)) ?? "\(count)"
        let countLabel = BayaanLocalizedText.tPlural(
            engine,
            "common:counts.reciters",
            count: Int64(count),
            params: [TranslationParam(key: "count", value: formattedCount)],
            language: language,
            en: count == 1 ? "1 reciter" : "\(count) reciters",
            ar: count == 0 ? "لا يوجد قرّاء" : (count == 1 ? "قارئ واحد" : (count == 2 ? "قارئان" : "\(count) قارئ"))
        )
        let teacherRaw = localizedTeacherLabel()
        let teacherLabel = language.isRTL ? teacherRaw : teacherRaw.uppercased()
        let nameLabel = localizedDisplayName()

        Button(action: onPress) {
            VStack(alignment: .leading, spacing: 0) {
                Text(teacherLabel)
                    .font(BayaanFont.ui(size: BayaanScale.ms(9), weight: .semibold, language: language))
                    .tracking(BayaanTypographyRegistry.safeTracking(0.8, for: language))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)

                Spacer(minLength: BayaanScale.ms(6))

                Text(nameLabel)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text(countLabel)
                    .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .regular, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .padding(.top, BayaanScale.ms(2))
            }
            .padding(BayaanScale.ms(12))
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(
                theme.text.opacity(0.06),
                in: RoundedRectangle(cornerRadius: radius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(theme.text.opacity(0.08), lineWidth: 1)
            )
            .bayaanZoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: radius)
        }
        .buttonStyle(BayaanHomeHeroPressStyle())
        .accessibilityLabel("\(teacherRaw), \(nameLabel), \(countLabel)")
        .accessibilityIdentifier("home_rewayah_card_\(rewayah.slug)")
    }
}

// MARK: - Home Card Action Localization (`locales/*/sheets.json` `homeCardOptions.*`)

internal enum HomeCardActionLocalization {
    static func label(
        for action: HomeCardActionModel,
        input: HomeCardOptionsInputModel,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        switch action.id {
        case .continue:
            return BayaanLocalizedText.t(
                engine,
                "sheets:homeCardOptions.continuePlaying",
                language: language,
                en: "Continue playing",
                ar: "متابعة التشغيل"
            )
        case .queue:
            return BayaanLocalizedText.t(
                engine,
                "sheets:homeCardOptions.addToQueue",
                language: language,
                en: "Add to queue",
                ar: "إضافة إلى قائمة الانتظار"
            )
        case .reciter:
            return BayaanLocalizedText.t(
                engine,
                "sheets:homeCardOptions.goToReciter",
                language: language,
                en: "Go to reciter",
                ar: "الانتقال إلى القارئ"
            )
        case .favorite:
            return input.isFavoriteReciter
                ? BayaanLocalizedText.t(
                    engine,
                    "sheets:homeCardOptions.removeReciterFromFavorites",
                    language: language,
                    en: "Remove reciter from favorites",
                    ar: "إزالة القارئ من المفضلة"
                )
                : BayaanLocalizedText.t(
                    engine,
                    "sheets:homeCardOptions.addReciterToFavorites",
                    language: language,
                    en: "Add reciter to favorites",
                    ar: "إضافة القارئ إلى المفضلة"
                )
        case .love:
            return input.isLoved
                ? BayaanLocalizedText.t(
                    engine,
                    "sheets:homeCardOptions.removeFromLoved",
                    language: language,
                    en: "Remove from loved",
                    ar: "إزالة من المحبّبة"
                )
                : BayaanLocalizedText.t(
                    engine,
                    "sheets:homeCardOptions.addToLoved",
                    language: language,
                    en: "Add to loved",
                    ar: "إضافة إلى المحبّبة"
                )
        case .collection:
            return BayaanLocalizedText.t(
                engine,
                "sheets:homeCardOptions.addToCollection",
                language: language,
                en: "Add to collection",
                ar: "إضافة إلى مكتبتي"
            )
        case .share:
            return BayaanLocalizedText.t(
                engine,
                "common:actions.share",
                language: language,
                en: "Share",
                ar: "مشاركة"
            )
        case .remove:
            return BayaanLocalizedText.t(
                engine,
                "sheets:homeCardOptions.removeFromRecents",
                language: language,
                en: "Remove from recents",
                ar: "إزالة من المسموعة مؤخرًا"
            )
        }
    }

    /// Resolves `HomeCardOptionsPlanModel` from Rust and ensures resolved user uploads can always be
    /// loved or added to playlists even when `reciterId` is nil/custom or `surahNumber` is nil.
    static func resolvedPlan(
        for input: HomeCardOptionsInputModel,
        engine: any BayaanEngineProtocol
    ) -> HomeCardOptionsPlanModel {
        let base = engine.resolveHomeCardOptions(input)
        guard base.isUpload, input.uploadResolved, input.variant == .recent else {
            return base
        }
        var actions = base.actions
        let hasLove = actions.contains { $0.id == .love }
        let hasCollection = actions.contains { $0.id == .collection }
        guard !hasLove || !hasCollection else {
            return base
        }
        let insertIdx = actions.firstIndex(where: { $0.id == .share || $0.id == .remove }) ?? actions.endIndex
        var additions: [HomeCardActionModel] = []
        if !hasLove {
            additions.append(
                HomeCardActionModel(
                    id: .love,
                    labelEn: input.isLoved ? "Remove from loved" : "Add to loved",
                    sfSymbol: input.isLoved ? "heart.fill" : "heart",
                    destructive: false
                )
            )
        }
        if !hasCollection {
            additions.append(
                HomeCardActionModel(
                    id: .collection,
                    labelEn: "Add to collection",
                    sfSymbol: "plus.circle",
                    destructive: false
                )
            )
        }
        actions.insert(contentsOf: additions, at: insertIdx)
        return HomeCardOptionsPlanModel(
            title: base.title,
            subtitle: base.subtitle,
            isUpload: base.isUpload,
            canAddToQueue: base.canAddToQueue,
            canUseReciter: base.canUseReciter,
            canUseRecitation: true,
            canShare: base.canShare,
            actions: actions
        )
    }
}

// MARK: - Home Card Options Sheet (`components/sheets/HomeCardOptionsSheet.tsx` 1:1)

public struct HomeCardOptionsRequest: Identifiable, Hashable, Sendable {
    public let id: String
    public let input: HomeCardOptionsInputModel
    public let reciterSlug: String?
    public let reciterImageUrl: String?
    public let recentEntryId: String?

    public init(
        id: String = UUID().uuidString,
        input: HomeCardOptionsInputModel,
        reciterSlug: String? = nil,
        reciterImageUrl: String? = nil,
        recentEntryId: String? = nil
    ) {
        self.id = id
        self.input = input
        self.reciterSlug = reciterSlug
        self.reciterImageUrl = reciterImageUrl
        self.recentEntryId = recentEntryId
    }
}

public struct HomeCardOptionsSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let request: HomeCardOptionsRequest
    public let engine: any BayaanEngineProtocol
    public let onAction: (HomeCardActionIdModel) -> Void

    public init(
        request: HomeCardOptionsRequest,
        engine: any BayaanEngineProtocol,
        onAction: @escaping (HomeCardActionIdModel) -> Void
    ) {
        self.request = request
        self.engine = engine
        self.onAction = onAction
    }

    public var body: some View {
        let plan = HomeCardActionLocalization.resolvedPlan(for: request.input, engine: engine)
        let normalActions = plan.actions.filter { !$0.destructive }
        let destructiveActions = plan.actions.filter { $0.destructive }

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            dismissAccessibilityIdentifier: "home_card_options_dismiss"
        ) {
            VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
                HStack(spacing: BayaanScale.ms(12)) {
                    HomeReciterPortraitView(
                        reciterId: request.input.reciterId,
                        slug: request.reciterSlug,
                        name: request.input.reciterName,
                        imageUrl: request.reciterImageUrl,
                        maxPixelSize: 180,
                        isUploadPlaceholder: plan.isUpload && request.reciterSlug == nil
                    )
                    .frame(width: BayaanScale.ms(48), height: BayaanScale.ms(48))
                    .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))

                    VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                        Text(plan.title)
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                        if let subtitle = plan.subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                                .foregroundStyle(theme.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, BayaanScale.ms(18))
                .padding(.top, BayaanScale.ms(4))

                if !normalActions.isEmpty {
                    BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                        ForEach(Array(normalActions.enumerated()), id: \.element.id) { index, action in
                            actionRow(action)
                            if index < normalActions.count - 1 {
                                BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                            }
                        }
                    }
                    .padding(.horizontal, BayaanScale.ms(16))
                }

                if !destructiveActions.isEmpty {
                    BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                        ForEach(Array(destructiveActions.enumerated()), id: \.element.id) { index, action in
                            actionRow(action)
                            if index < destructiveActions.count - 1 {
                                BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                            }
                        }
                    }
                    .padding(.horizontal, BayaanScale.ms(16))
                }
            }
            .padding(.bottom, BayaanScale.ms(20))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home_card_options_sheet")
        }
    }

    private func actionRow(_ action: HomeCardActionModel) -> some View {
        let tint: Color = action.destructive ? Color(bayaanHex: "#ff4444") : theme.text
        return Button {
            let actionId = action.id
            let callback = onAction
            dismiss()
            switch actionId {
            case .share, .collection, .reciter:
                // iOS drops UIActivityViewController / follow-up sheets / nav pushes presented
                // while this action sheet is still dismissing (`homeCardOptions.tsx:110,207,234`).
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(300))
                    callback(actionId)
                }
            default:
                callback(actionId)
            }
        } label: {
            HStack(spacing: BayaanScale.ms(12)) {
                Image(systemName: action.sfSymbol)
                    .font(.system(size: BayaanScale.ms(17), weight: .medium))
                    .foregroundStyle(tint)
                    .frame(width: BayaanScale.ms(22))
                Text(
                    HomeCardActionLocalization.label(
                        for: action,
                        input: request.input,
                        engine: engine,
                        language: language
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .medium, language: language))
                    .foregroundStyle(tint)
                Spacer()
            }
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(13))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home_card_option_\(action.id.rawValue)")
    }
}

// MARK: - Adhkar Session Options Sheet (`components/sheets/AdhkarSessionOptionsSheet.tsx` 1:1)

public struct AdhkarSessionOptionsSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let session: AdhkarPlaybackSessionModel
    public let engine: any BayaanEngineProtocol
    public let onStopSession: () -> Void

    @State private var artwork: BayaanPlatformImage?

    public init(
        session: AdhkarPlaybackSessionModel,
        engine: any BayaanEngineProtocol,
        onStopSession: @escaping () -> Void
    ) {
        self.session = session
        self.engine = engine
        self.onStopSession = onStopSession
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

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            dismissAccessibilityIdentifier: "adhkar_session_options_dismiss"
        ) {
            VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
                HStack(spacing: BayaanScale.ms(12)) {
                    ZStack {
                        theme.primary.opacity(0.12)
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
                                .font(.system(size: BayaanScale.ms(18), weight: .semibold))
                                .foregroundStyle(theme.primary)
                        }
                    }
                    .frame(width: BayaanScale.ms(48), height: BayaanScale.ms(48))
                    .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))

                    VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                        Text(session.listTitle)
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                        Text(
                            BayaanLocalizedText.tWith(
                                engine,
                                "home:adhkar.dhikrPosition",
                                params: [
                                    TranslationParam(key: "current", value: engine.formatNumber(Int64(current))),
                                    TranslationParam(key: "total", value: engine.formatNumber(Int64(total))),
                                ],
                                language: language,
                                en: "Dhikr \(current) of \(total)",
                                ar: "الذكر \(current) من \(total)"
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(.horizontal, BayaanScale.ms(18))
                .padding(.top, BayaanScale.ms(4))

                // Exact `AdhkarSessionOptionsSheet.tsx`: single destructive "Stop adhkar" action
                BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                    optionButton(
                        symbol: "stop.circle",
                        label: BayaanLocalizedText.t(
                            engine,
                            "home:adhkar.stopSession",
                            language: language,
                            en: "Stop adhkar",
                            ar: "إنهاء الأذكار"
                        ),
                        destructive: true,
                        identifier: "adhkar_session_option_stop"
                    ) {
                        dismiss()
                        onStopSession()
                    }
                }
                .padding(.horizontal, BayaanScale.ms(16))
            }
            .padding(.bottom, BayaanScale.ms(20))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("adhkar_session_options_sheet")
        }
        .task(id: imageStem ?? "none") {
            guard let stem = imageStem else { return }
            artwork = await BayaanAssetResolver.shared.loadAdhkarImageAsync(named: stem, maxPixelSize: 180)
        }
    }

    private func optionButton(
        symbol: String,
        label: String,
        destructive: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        let tint: Color = destructive ? Color(bayaanHex: "#ff4444") : theme.text
        return Button(action: action) {
            HStack(spacing: BayaanScale.ms(12)) {
                Image(systemName: symbol)
                    .font(.system(size: BayaanScale.ms(17), weight: .medium))
                    .foregroundStyle(tint)
                    .frame(width: BayaanScale.ms(22))
                Text(label)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .medium, language: language))
                    .foregroundStyle(tint)
                Spacer()
            }
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(13))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

// MARK: - Add To Playlist Picker Sheet (Backed by Rust UserDb Playlists)

public struct HomeAddToPlaylistRequest: Identifiable, Hashable, Sendable {
    public let id: String
    public let surahId: UInt16
    public let reciterId: String
    public let rewayatId: String?
    public let userRecitationId: String?
    public let displayTitle: String

    public init(
        id: String = UUID().uuidString,
        surahId: UInt16,
        reciterId: String,
        rewayatId: String?,
        userRecitationId: String?,
        displayTitle: String
    ) {
        self.id = id
        self.surahId = surahId
        self.reciterId = reciterId
        self.rewayatId = rewayatId
        self.userRecitationId = userRecitationId
        self.displayTitle = displayTitle
    }
}

public struct HomeAddToPlaylistSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let request: HomeAddToPlaylistRequest
    public let engine: any BayaanEngineProtocol
    public let onAdded: (String) -> Void

    @State private var playlists: [UserPlaylistRecord] = []
    @State private var newPlaylistName: String = ""
    @State private var errorMessage: String?

    public init(
        request: HomeAddToPlaylistRequest,
        engine: any BayaanEngineProtocol,
        onAdded: @escaping (String) -> Void = { _ in }
    ) {
        self.request = request
        self.engine = engine
        self.onAdded = onAdded
    }

    public var body: some View {
        let addToPlaylistTitle = BayaanLocalizedText.t(
            engine,
            "collection:collectionScreen.addToCollection",
            language: language,
            en: "Add to Collection",
            ar: "إضافة إلى مكتبتي"
        )
        let newPlaylistPlaceholder = BayaanLocalizedText.t(
            engine,
            "sheets:createPlaylist.nameLabel",
            language: language,
            en: "Playlist Name",
            ar: "اسم قائمة التشغيل"
        )
        let createButtonLabel = BayaanLocalizedText.t(
            engine,
            "common:actions.create",
            language: language,
            en: "Create",
            ar: "إنشاء"
        )

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            dismissAccessibilityIdentifier: "home_add_to_playlist_dismiss"
        ) {
            VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
                VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                    Text(addToPlaylistTitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                    Text(request.displayTitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, BayaanScale.ms(18))

                HStack(spacing: BayaanScale.ms(8)) {
                    TextField(newPlaylistPlaceholder, text: $newPlaylistName)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                        .padding(.horizontal, BayaanScale.ms(12))
                        .padding(.vertical, BayaanScale.ms(10))
                        .background(theme.text.opacity(0.06), in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))

                    Button(createButtonLabel) {
                        createAndAdd()
                    }
                    .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .semibold, language: language))
                    .foregroundStyle(.white)
                    .padding(.horizontal, BayaanScale.ms(14))
                    .padding(.vertical, BayaanScale.ms(10))
                    .background(theme.primary, in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))
                    .buttonStyle(.plain)
                    .disabled(newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, BayaanScale.ms(16))

                if let errorMessage {
                    Text(errorMessage)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                        .foregroundStyle(theme.error)
                        .padding(.horizontal, BayaanScale.ms(18))
                }

                if !playlists.isEmpty {
                    ScrollView {
                        BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                            ForEach(Array(playlists.enumerated()), id: \.element.id) { idx, playlist in
                                let itemCount = Int(playlist.itemCount)
                                let formattedItemCount = engine.formatNumber(Int64(itemCount))
                                let surahCountText = BayaanLocalizedText.tPlural(
                                    engine,
                                    "common:counts.surahs",
                                    count: Int64(itemCount),
                                    params: [TranslationParam(key: "count", value: formattedItemCount)],
                                    language: language,
                                    en: itemCount == 1 ? "1 surah" : "\(itemCount) surahs",
                                    ar: itemCount == 0 ? "لا توجد سور" : (itemCount == 1 ? "سورة واحدة" : "\(itemCount) سورة")
                                )
                                Button {
                                    addTrack(to: playlist)
                                } label: {
                                    HStack(spacing: BayaanScale.ms(12)) {
                                        Circle()
                                            .fill(Color(bayaanHex: playlist.color).opacity(0.18))
                                            .frame(width: BayaanScale.ms(32), height: BayaanScale.ms(32))
                                            .overlay {
                                                BayaanIconView(.playlist, size: BayaanScale.ms(15), color: Color(bayaanHex: playlist.color))
                                            }
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(playlist.name)
                                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                                .foregroundStyle(theme.text)
                                            Text(surahCountText)
                                                .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: language))
                                                .foregroundStyle(theme.textSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: "plus.circle")
                                            .foregroundStyle(theme.textSecondary)
                                    }
                                    .padding(.horizontal, BayaanScale.ms(14))
                                    .padding(.vertical, BayaanScale.ms(11))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if idx < playlists.count - 1 {
                                    BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                                }
                            }
                        }
                        .padding(.horizontal, BayaanScale.ms(16))
                    }
                    .frame(maxHeight: 280)
                }
            }
            .padding(.bottom, BayaanScale.ms(20))
        }
        .onAppear {
            playlists = (try? engine.listPlaylists()) ?? []
        }
    }

    private func createAndAdd() {
        errorMessage = nil
        do {
            let validName = try engine.validatePlaylistName(newPlaylistName)
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let color = engine.pickNextPlaylistColor(existingColors: playlists.map(\.color))
            let created = UserPlaylistRecord(
                id: UUID().uuidString,
                name: validName,
                description: nil,
                color: color,
                createdAtMs: nowMs,
                updatedAtMs: nowMs,
                itemCount: 0
            )
            try engine.createPlaylist(created)
            addTrack(to: created)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func addTrack(to playlist: UserPlaylistRecord) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let existingCount = (try? engine.listPlaylistTracks(playlistId: playlist.id).count) ?? Int(playlist.itemCount)
        let track = PlaylistTrackRecord(
            id: UUID().uuidString,
            playlistId: playlist.id,
            surahNumber: request.surahId,
            reciterId: request.reciterId,
            rewayatId: request.rewayatId,
            userRecitationId: request.userRecitationId,
            orderIndex: UInt32(existingCount),
            addedAtMs: nowMs
        )
        _ = try? engine.addPlaylistTrackDedup(track, nowMs: nowMs)
        onAdded(playlist.id)
        dismiss()
    }
}
