import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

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
    @Environment(\.bayaanPageIsUnseen) private var isUnseen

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
                .padding(.top, BayaanScale.ms(4))
                .padding(.bottom, BayaanScale.ms(4))

            // Distinct rounded `playbackZone` container (`recentCardStyles.ts:50-92`)
            VStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
                Text(displaySurahTitle)
                    .font(BayaanFont.ui(size: BayaanScale.ms(9.5), weight: .medium, language: language))
                    .tracking(BayaanTypographyRegistry.safeTracking(-0.2, for: language))
                    .foregroundStyle(theme.text.opacity(0.70))
                    .lineLimit(1)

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
                            Rectangle()
                                .fill(theme.text.opacity(0.08))
                            Rectangle()
                                .fill(theme.text.opacity(0.35))
                                .frame(width: max(0, trackProxy.size.width * CGFloat(clampedProgress)))
                        }
                        .clipShape(Capsule())
                    }
                    .frame(height: BayaanScale.ms(3))

                    if !displayRemaining.isEmpty {
                        Text(displayRemaining)
                            .font(BayaanFont.ui(size: BayaanScale.ms(7.5), weight: .bold, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(minWidth: BayaanScale.ms(12), alignment: .trailing)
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
        .onChange(of: isUnseen) { _, _ in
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
        guard isCurrentTrack, isScreenActive, !isUnseen, let timeClock else {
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
