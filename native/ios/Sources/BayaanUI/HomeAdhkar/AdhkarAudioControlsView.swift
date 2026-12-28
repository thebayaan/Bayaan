import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Adhkar Audio Controls Dock (`components/adhkar/AdhkarAudioControls.tsx` 1:1)

public struct AdhkarAudioControlsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let listId: String
    public let dhikr: DhikrItem
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var coordinator: AdhkarPlaybackCoordinator
    public let isSaved: Bool
    public let onToggleSave: () -> Void
    public let onOpenCopy: () -> Void
    public let onShare: () -> Void
    public let onOpenLayout: () -> Void
    /// When set, iPad offers the copy options in a popover on the copy button instead of `onOpenCopy`.
    public let onCopied: (() -> Void)?

    @State private var showCopyMenu = false
    @State private var hasAudio: Bool

    public init(
        listId: String,
        dhikr: DhikrItem,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        coordinator: AdhkarPlaybackCoordinator = .shared,
        isSaved: Bool,
        onToggleSave: @escaping () -> Void,
        onOpenCopy: @escaping () -> Void,
        onShare: @escaping () -> Void,
        onOpenLayout: @escaping () -> Void,
        onCopied: (() -> Void)? = nil
    ) {
        self.listId = listId
        self.dhikr = dhikr
        self.engine = engine
        self.player = player
        self.coordinator = coordinator
        self.isSaved = isSaved
        self.onToggleSave = onToggleSave
        self.onOpenCopy = onOpenCopy
        self.onShare = onShare
        self.onOpenLayout = onOpenLayout
        self.onCopied = onCopied
        self._hasAudio = State(
            initialValue: (dhikr.audioFile?.isEmpty == false) || (dhikr.audioUrl?.isEmpty == false)
        )
    }

    private var isCurrentTrack: Bool {
        coordinator.isDhikrCurrent(listId: listId, dhikrId: dhikr.id)
    }

    private var isPlayingTrack: Bool {
        coordinator.isDhikrPlaying(listId: listId, dhikrId: dhikr.id)
    }

    private var isLoadingTrack: Bool {
        isCurrentTrack && coordinator.session?.status == .loading
    }

    private var isPlayAllActive: Bool {
        coordinator.session?.listId == listId && coordinator.session?.mode == .all
    }

    private var isRepeatOn: Bool {
        coordinator.isRepeatActive(listId: listId, dhikrId: dhikr.id)
    }

    private var copyButton: some View {
        Button {
            if onCopied != nil, BayaanScale.isTablet {
                showCopyMenu = true
            } else {
                onOpenCopy()
            }
        } label: {
            BayaanIconView(.copy, size: BayaanScale.ms(18), color: theme.textSecondary)
                .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.copyArabic", fallback: language == .ar ? "نسخ النص العربي" : "Copy Arabic text")
        )
        .accessibilityIdentifier("dhikr_reader_copy_button")
        .popover(isPresented: $showCopyMenu) {
            copyMenu
        }
    }

    private var copyMenu: some View {
        AdhkarCopyOptionsSheetView(dhikr: dhikr, engine: engine, asMenu: true) {
            onCopied?()
        }
        .environment(\.bayaanTheme, theme)
        .environment(\.bayaanLanguage, language)
        .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Exact `AdhkarAudioControls.tsx` progress slider row (fixed `ms(40)` height, visible even when idle)
            if hasAudio {
                AdhkarScrubberView(
                    listId: listId,
                    dhikr: dhikr,
                    engine: engine,
                    player: player,
                    coordinator: coordinator
                )
            }

            // Centered `buttonsRow` (`gap: ms(4)`, NO Spacer, ms(36)xms(36) ms(10)-radius rounded square Play)
            HStack(spacing: BayaanScale.ms(4)) {
                if hasAudio {
                    Button {
                        if isCurrentTrack {
                            coordinator.toggle(engine: engine, player: player)
                        } else {
                            coordinator.pressCard(
                                listId: listId,
                                dhikrId: dhikr.id,
                                engine: engine,
                                player: player
                            )
                        }
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                                .fill(theme.text)
                            if isLoadingTrack {
                                ProgressView()
                                    .tint(theme.background)
                                    .scaleEffect(0.70)
                            } else {
                                BayaanIconView(
                                    isPlayingTrack ? .pause : .play,
                                    size: BayaanScale.ms(14),
                                    color: theme.background
                                )
                                .padding(.leading, isPlayingTrack ? 0 : BayaanScale.ms(2))
                                .environment(\.layoutDirection, .leftToRight)
                            }
                        }
                        .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                    }
                    .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.94))
                    .accessibilityLabel(
                        isPlayingTrack
                            ? AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.pauseAudio", fallback: language == .ar ? "إيقاف الصوت مؤقتًا" : "Pause audio")
                            : AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.playAudio", fallback: language == .ar ? "تشغيل الصوت" : "Play audio")
                    )
                    .accessibilityIdentifier("dhikr_reader_play_button")

                    // Repeat button strictly hidden during Play-All mode (`AdhkarAudioControls.tsx:265-288`)
                    if !isPlayAllActive {
                        Button {
                            coordinator.toggleRepeat(
                                listId: listId,
                                dhikrId: dhikr.id,
                                engine: engine,
                                player: player
                            )
                        } label: {
                            BayaanIconView(
                                .repeat,
                                size: BayaanScale.ms(20),
                                color: isRepeatOn ? theme.text : theme.textSecondary
                            )
                            .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                            .background(
                                isRepeatOn ? theme.text.opacity(0.125) : Color.clear,
                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            isRepeatOn
                                ? AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.disableRepeat", fallback: language == .ar ? "إيقاف التكرار" : "Disable repeat")
                                : AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.enableRepeat", fallback: language == .ar ? "تفعيل التكرار" : "Enable repeat")
                        )
                        .accessibilityAddTraits(isRepeatOn ? .isSelected : [])
                        .accessibilityIdentifier("dhikr_reader_repeat_toggle")
                    }
                }

                HStack(spacing: 0) {
                    copyButton

                    Button(action: onToggleSave) {
                        Group {
                            if isSaved {
                                Image(systemName: "bookmark.fill")
                                    .font(.system(size: BayaanScale.ms(18), weight: .regular))
                                    .foregroundStyle(theme.text)
                            } else {
                                BayaanExtendedIconView(
                                    .featherBookmark,
                                    size: BayaanScale.ms(18),
                                    color: theme.textSecondary
                                )
                            }
                        }
                        .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        isSaved
                            ? AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.removeBookmark", fallback: language == .ar ? "إزالة العلامة المرجعية" : "Remove bookmark")
                            : AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.addBookmark", fallback: language == .ar ? "إضافة علامة مرجعية" : "Add bookmark")
                    )
                    .accessibilityAddTraits(isSaved ? .isSelected : [])
                    .accessibilityIdentifier("dhikr_reader_bookmark_button")

                    Button(action: onShare) {
                        BayaanExtendedIconView(
                            .featherShare,
                            size: BayaanScale.ms(18),
                            color: theme.textSecondary
                        )
                        .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.shareDhikr", fallback: language == .ar ? "مشاركة الذكر" : "Share dhikr")
                    )
                    .accessibilityIdentifier("dhikr_reader_share_button")

                    Button(action: onOpenLayout) {
                        BayaanExtendedIconView(
                            .featherSliders,
                            size: BayaanScale.ms(18),
                            color: theme.textSecondary
                        )
                        .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.layoutSettings", fallback: language == .ar ? "إعدادات العرض" : "Layout settings")
                    )
                    .accessibilityIdentifier("dhikr_reader_layout_button")
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .task(id: "\(listId)|\(dhikr.id)") {
            let eng = engine
            let superId: String? = listId == "saved" ? nil : listId
            let dhikrId = dhikr.id
            let fallback = (dhikr.audioFile?.isEmpty == false) || (dhikr.audioUrl?.isEmpty == false)
            let resolved: Bool = await Task.detached(priority: .userInitiated) {
                if let detailed = try? eng.resolveAdhkarAudioDetailed(superId: superId, dhikrId: dhikrId) {
                    return (detailed.audioFile?.isEmpty == false) || (detailed.remoteUrl?.isEmpty == false)
                }
                return fallback
            }.value
            guard !Task.isCancelled else { return }
            if hasAudio != resolved {
                hasAudio = resolved
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dhikr_audio_controls")
    }
}

/// The progress bar of the dhikr. A view of its own, because the clock ticks twenty times a second and the
/// buttons beside it need not be made again for that.
private struct AdhkarScrubberView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let listId: String
    let dhikr: DhikrItem
    let engine: any BayaanEngineProtocol
    let player: BayaanAudioPlayer
    let coordinator: AdhkarPlaybackCoordinator

    @State private var clockPositionSec: Double = 0
    @State private var clockDurationSec: Double = 0
    @State private var clockToken: UUID?
    @GestureState private var isScrubbing: Bool = false
    @State private var scrubPositionSec: Double = 0

    private var isCurrentTrack: Bool {
        coordinator.isDhikrCurrent(listId: listId, dhikrId: dhikr.id)
    }

    var body: some View {
        let effectiveDuration = max(0, isCurrentTrack ? (clockDurationSec > 0 ? clockDurationSec : (coordinator.session?.durationSec ?? 0)) : 0)
        let displayedPosition = isScrubbing ? scrubPositionSec : (isCurrentTrack ? clockPositionSec : 0)
        let canScrub = isCurrentTrack && effectiveDuration > 0.25
        let progress = canScrub ? min(1.0, max(0.0, displayedPosition / effectiveDuration)) : 0.0

        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(theme.text.opacity(0.30))
                    .frame(height: BayaanScale.ms(4))
                if progress > 0 {
                    Capsule()
                        .fill(theme.text)
                        .frame(width: width * CGFloat(progress), height: BayaanScale.ms(4))
                }
                if isScrubbing {
                    Circle()
                        .fill(theme.text)
                        .frame(width: BayaanScale.ms(14), height: BayaanScale.ms(14))
                        .offset(x: max(0, min(width - BayaanScale.ms(14), width * CGFloat(progress) - BayaanScale.ms(7))))
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isScrubbing) { _, state, _ in
                        if canScrub {
                            state = true
                        }
                    }
                    .onChanged { value in
                        guard canScrub else { return }
                        let ratio = min(1.0, max(0.0, Double(value.location.x / width)))
                        scrubPositionSec = ratio * effectiveDuration
                    }
                    .onEnded { value in
                        guard canScrub else { return }
                        let ratio = min(1.0, max(0.0, Double(value.location.x / width)))
                        let target = ratio * effectiveDuration
                        clockPositionSec = target
                        coordinator.seek(toSeconds: target, engine: engine, player: player)
                    },
                // With nothing to scrub, a swipe that starts here has to reach the page and the pager.
                including: canScrub ? .all : .subviews
            )
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(height: BayaanScale.ms(40))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(scrubberLabel)
        .accessibilityValue(scrubberValue(progress: progress))
        .accessibilityAdjustableAction { direction in
            step(direction, from: displayedPosition, duration: effectiveDuration)
        }
        .accessibilityHidden(!canScrub)
        .accessibilityIdentifier("dhikr_reader_scrubber")
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.bottom, BayaanScale.ms(8))
        .onAppear {
            seedFromCoordinatorSession()
            attachTimeClock()
        }
        .onChange(of: coordinator.sessionRevision) { _, _ in
            seedFromCoordinatorSession()
        }
        .onChange(of: isCurrentTrack) { _, _ in
            seedFromCoordinatorSession()
        }
        .onDisappear {
            detachTimeClock()
        }
    }

    private func seedFromCoordinatorSession() {
        guard isCurrentTrack, let session = coordinator.session else {
            clockPositionSec = 0
            clockDurationSec = 0
            return
        }
        let expectedTrackId = "adhkar:\(dhikr.id)"
        if player.activeChannel == .adhkar,
           (player.currentTrackSummary == nil || player.currentTrackSummary?.id == expectedTrackId)
        {
            let liveMs = player.playbackState.positionMs
            let posMs = liveMs > 0 ? liveMs : player.timeClock.positionMs
            let durMs = max(player.effectiveDurationMs, player.timeClock.durationMs)
            clockPositionSec = posMs > 0 ? Double(posMs) / 1000.0 : session.positionSec
            clockDurationSec = durMs > 0 ? Double(durMs) / 1000.0 : (session.durationSec ?? 0)
        } else {
            clockPositionSec = session.positionSec
            clockDurationSec = session.durationSec ?? 0
        }
    }

    private func attachTimeClock() {
        guard clockToken == nil else { return }
        let expectedTrackId = "adhkar:\(dhikr.id)"
        clockToken = player.timeClock.addObserver { posMs, durMs in
            guard isCurrentTrack,
                  player.activeChannel == .adhkar,
                  (player.currentTrackSummary == nil || player.currentTrackSummary?.id == expectedTrackId)
            else { return }
            clockPositionSec = Double(posMs) / 1000.0
            if durMs > 0 {
                clockDurationSec = Double(durMs) / 1000.0
            }
        }
    }

    private func detachTimeClock() {
        if let token = clockToken {
            player.timeClock.removeObserver(token)
            clockToken = nil
        }
    }

    private var scrubberLabel: String {
        AdhkarMetadataLookup.t(
            engine,
            "native:adhkar.playbackPosition",
            fallback: language == .ar ? "موضع التشغيل" : "Playback position"
        )
    }

    private func scrubberValue(progress: Double) -> String {
        let percent = engine.formatNumber(Int64((progress * 100).rounded()))
        return AdhkarMetadataLookup.tWith(
            engine,
            "player:adhkar.tasbeeh.percent",
            params: [TranslationParam(key: "value", value: percent)],
            fallback: language == .ar ? "\(percent)٪" : "\(percent)%"
        )
    }

    private func step(_ direction: AccessibilityAdjustmentDirection, from position: Double, duration: Double) {
        guard direction == .increment || direction == .decrement, duration > 0 else { return }
        let target = AdhkarReaderMetrics.steppedPosition(
            from: position,
            duration: duration,
            forward: direction == .increment
        )
        clockPositionSec = target
        coordinator.seek(toSeconds: target, engine: engine, player: player)
    }
}
