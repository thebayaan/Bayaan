import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Shared Artwork & Forced-LTR ±15s Seek Glyph

public struct PlayerReciterArtwork: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let track: AudioTrack?
    public let size: CGFloat
    public let cornerRadius: CGFloat

    public init(track: AudioTrack?, size: CGFloat, cornerRadius: CGFloat) {
        self.track = track
        self.size = size
        self.cornerRadius = cornerRadius
    }

    private var isUploadWithoutArtwork: Bool {
        guard let track else { return false }
        return track.source != .adhkar
            && track.localPath != nil
            && (track.artworkUrl?.isEmpty ?? true)
            && (track.reciterId?.isEmpty ?? true)
    }

    private var isAdhkarWithoutArtwork: Bool {
        guard let track else { return false }
        return track.source == .adhkar && (track.artworkUrl?.isEmpty ?? true)
    }

    public var body: some View {
        let palette = SurahMeshPalettes.palette(forSurah: Int(track?.surah ?? 1))
        let targetPx: Int = {
            let scaled = max(150, min(960, Int((size * 3).rounded())))
            return scaled == 360 ? 364 : scaled
        }()

        ZStack {
            if isUploadWithoutArtwork {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(theme.groupedCardColor)
                BayaanIconView(.microphone, size: size * 0.36, color: theme.textSecondary)
            } else if isAdhkarWithoutArtwork {
                SurahGradientMesh(palette: palette, isDark: theme.isDarkMode, intensity: 1.5)
                Image(systemName: "hands.sparkles")
                    .font(.system(size: max(18, size * 0.34), weight: .regular))
                    .foregroundStyle(theme.text.opacity(0.85))
            } else if let artist = track?.artist, !artist.isEmpty {
                BayaanAsyncReciterPortraitView(
                    artistName: artist,
                    artworkUrl: track?.artworkUrl,
                    maxPixelSize: targetPx
                ) {
                    fallbackArt(palette: palette)
                }
            } else if let urlStr = track?.artworkUrl, let url = URL(string: urlStr) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        fallbackArt(palette: palette)
                    }
                }
            } else {
                fallbackArt(palette: palette)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private func fallbackArt(palette: BayaanMeshPalette) -> some View {
        let artist = track?.artist ?? BayaanPlayerStudyL10n.appName(language: language)
        let initials = artist
            .split(separator: " ")
            .prefix(2)
            .compactMap(\.first)
            .map(String.init)
            .joined()
        return ZStack {
            SurahGradientMesh(palette: palette, isDark: theme.isDarkMode, intensity: 1.7)
            Text(initials.isEmpty ? (language == .ar ? "ب" : "B") : initials)
                .font(BayaanFont.ui(size: max(13, size * 0.24), weight: .bold, language: language))
                .foregroundStyle(theme.text.opacity(0.85))
        }
    }
}

public struct PlayerSeekBadgeGlyph: View {
    public let forward: Bool
    public let color: Color
    public let language: LanguageCode
    public let isTablet: Bool

    public init(
        forward: Bool,
        color: Color,
        language: LanguageCode,
        isTablet: Bool = false
    ) {
        self.forward = forward
        self.color = color
        self.language = language
        self.isTablet = isTablet
    }

    public var body: some View {
        // Exact `Controls.tsx:226-255` (phone: @ms(24) icon + tightly nested @ms(14)/@ms(13) bold "15")
        // and `PlayerParts.tsx:648-666` (tablet: 26pt icon + tucked 12pt bold "15" centered in 30x30 box).
        let iconSize: CGFloat = isTablet ? 26 : BayaanScale.ms(24)
        let labelFontSize: CGFloat = isTablet ? 12 : BayaanScale.ms(forward ? 14 : 13)
        let strokeWidth: CGFloat = iconSize * 0.02

        if isTablet {
            ZStack(alignment: forward ? .bottomTrailing : .bottomLeading) {
                PlayerSeekArrowShape(forward: forward)
                    .fill(color)
                    .overlay(
                        PlayerSeekArrowShape(forward: forward)
                            .stroke(color, lineWidth: strokeWidth)
                    )
                    .frame(width: iconSize, height: iconSize)

                Text(ListeningFormatting.localizeDigits("15", language: language))
                    .font(BayaanFont.ui(size: labelFontSize, weight: .bold, language: language))
                    .foregroundStyle(color)
                    .offset(x: forward ? 0.5 : -0.5, y: 0.5)
            }
            .frame(width: iconSize, height: iconSize)
            .frame(width: 30, height: 30)
            .environment(\.layoutDirection, .leftToRight)
        } else {
            ZStack(alignment: forward ? .bottomTrailing : .bottomLeading) {
                PlayerSeekArrowShape(forward: forward)
                    .fill(color)
                    .overlay(
                        PlayerSeekArrowShape(forward: forward)
                            .stroke(color, lineWidth: strokeWidth)
                    )
                    .frame(width: iconSize, height: iconSize)

                Text(ListeningFormatting.localizeDigits("15", language: language))
                    .font(.system(size: labelFontSize, weight: .bold))
                    .foregroundStyle(color)
                    .offset(x: forward ? 0.5 : -0.5, y: 1.0)
            }
            .frame(width: iconSize, height: iconSize)
            .padding(.horizontal, BayaanScale.ms(1))
            .environment(\.layoutDirection, .leftToRight)
        }
    }
}

/// Isolated leaf scrubber view driven directly by `player.timeClock` via `CALayer` + `UILabel`
/// on iOS (`CATransaction.setDisableActions(true)`) so 5.5 Hz playback updates produce ZERO
/// SwiftUI layout invalidations and ZERO interference with open iOS 26 native `UIMenu` popovers.
struct TabletLiveScrubberView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let player: BayaanAudioPlayer

    var body: some View {
        #if os(iOS)
        BayaanNativeScrubberRepresentable(
            player: player,
            primaryColor: UIColor(theme.text),
            secondaryColor: UIColor(theme.textSecondary),
            language: language,
            labelsOnTop: false,
            labelFontSize: 13
        )
        #else
        BayaanFallbackScrubberView(player: player, labelsOnTop: false, labelFontSize: 13)
        #endif
    }
}

#if os(iOS)
internal struct BayaanNativeScrubberRepresentable: UIViewRepresentable {
    let player: BayaanAudioPlayer
    let primaryColor: UIColor
    let secondaryColor: UIColor
    let language: LanguageCode
    let labelsOnTop: Bool
    let labelFontSize: CGFloat
    /// The text size setting in percent. Not private, so that the memberwise initializer stays internal.
    @ScaledMetric(relativeTo: .footnote) var textScale: CGFloat = 100

    func makeCoordinator() -> Coordinator {
        Coordinator(player: player)
    }

    func makeUIView(context: Context) -> BayaanNativeScrubberUIView {
        let view = BayaanNativeScrubberUIView(
            labelsOnTop: labelsOnTop,
            labelFontSize: labelFontSize
        )
        view.applyStyle(
            primaryColor: primaryColor,
            secondaryColor: secondaryColor,
            language: language
        )
        view.applyTextScale(textScale / 100)
        view.onSeekCommit = { [weak player] targetMs in
            player?.dispatch(.seekTo(positionMs: targetMs))
        }
        view.onStepForward = { [weak player] in
            player?.skipForward15()
        }
        view.onStepBackward = { [weak player] in
            player?.skipBackward15()
        }
        context.coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: BayaanNativeScrubberUIView, context: Context) {
        uiView.applyStyle(
            primaryColor: primaryColor,
            secondaryColor: secondaryColor,
            language: language
        )
        uiView.applyTextScale(textScale / 100)
        context.coordinator.rebindIfNeeded(player: player, view: uiView)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: BayaanNativeScrubberUIView,
        context: Context
    ) -> CGSize? {
        uiView.applyTextScale(textScale / 100)
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: uiView.intrinsicContentSize.height)
    }

    @MainActor
    final class Coordinator {
        private weak var player: BayaanAudioPlayer?
        private weak var view: BayaanNativeScrubberUIView?
        private var observerToken: UUID?

        init(player: BayaanAudioPlayer) {
            self.player = player
        }

        func attach(to view: BayaanNativeScrubberUIView) {
            self.view = view
            bind()
        }

        func rebindIfNeeded(player: BayaanAudioPlayer, view: BayaanNativeScrubberUIView) {
            if self.player !== player || self.view !== view || observerToken == nil {
                detach()
                self.player = player
                self.view = view
                bind()
            }
        }

        private func bind() {
            guard let player, let view else { return }
            observerToken = player.timeClock.addObserver { [weak view] posMs, durMs in
                view?.updateTime(positionMs: posMs, durationMs: durMs)
            }
        }

        private func detach() {
            if let token = observerToken {
                player?.timeClock.removeObserver(token)
                observerToken = nil
            }
        }

        deinit {
            if let token = observerToken, let player {
                Task { @MainActor in
                    player.timeClock.removeObserver(token)
                }
            }
        }
    }
}

/// VoiceOver sends increment and decrement to the focused element only, which is the track.
private final class BayaanScrubberTrackView: UIView {
    var onIncrement: (() -> Void)?
    var onDecrement: (() -> Void)?

    override func accessibilityIncrement() {
        onIncrement?()
    }

    override func accessibilityDecrement() {
        onDecrement?()
    }
}

@MainActor
internal final class BayaanNativeScrubberUIView: UIView, UIGestureRecognizerDelegate {
    private let labelsOnTop: Bool
    private let labelFontSize: CGFloat
    private var textScale: CGFloat = 1

    private let trackContainer = BayaanScrubberTrackView()
    private let trackBgLayer = CALayer()
    private let trackFillLayer = CALayer()
    private let thumbLayer = CALayer()

    private let elapsedLabel = UILabel()
    private let remainingLabel = UILabel()

    private var primaryColor: UIColor = .label
    private var secondaryColor: UIColor = .secondaryLabel
    private var language: LanguageCode = .en

    private var durationMs: UInt64 = 0
    private var livePositionMs: UInt64 = 0
    private var isScrubbing: Bool = false
    private var scrubPositionMs: UInt64 = 0
    private var lastRenderedElapsedSec: UInt64 = UInt64.max
    private var lastRenderedRemainingSec: UInt64 = UInt64.max

    var onSeekCommit: ((UInt64) -> Void)?
    var onStepForward: (() -> Void)?
    var onStepBackward: (() -> Void)?

    init(labelsOnTop: Bool, labelFontSize: CGFloat) {
        self.labelsOnTop = labelsOnTop
        self.labelFontSize = labelFontSize
        super.init(frame: .zero)
        semanticContentAttribute = .forceLeftToRight
        isOpaque = false
        backgroundColor = .clear

        trackContainer.semanticContentAttribute = .forceLeftToRight
        trackContainer.backgroundColor = .clear
        trackContainer.isAccessibilityElement = true
        trackContainer.accessibilityIdentifier = "player_scrubber"
        trackContainer.accessibilityLabel = "Playback Position"
        trackContainer.accessibilityTraits = .adjustable
        trackContainer.onIncrement = { [weak self] in self?.onStepForward?() }
        trackContainer.onDecrement = { [weak self] in self?.onStepBackward?() }
        addSubview(trackContainer)

        trackContainer.layer.addSublayer(trackBgLayer)
        trackContainer.layer.addSublayer(trackFillLayer)
        thumbLayer.shadowColor = UIColor.black.cgColor
        thumbLayer.shadowOpacity = 0.18
        thumbLayer.shadowRadius = 2
        thumbLayer.shadowOffset = CGSize(width: 0, height: 1)
        trackContainer.layer.addSublayer(thumbLayer)

        applyLabelFont()
        elapsedLabel.textAlignment = .left
        elapsedLabel.isAccessibilityElement = false
        addSubview(elapsedLabel)

        remainingLabel.textAlignment = .right
        remainingLabel.isAccessibilityElement = false
        addSubview(remainingLabel)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.delegate = self
        trackContainer.addGestureRecognizer(pan)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        trackContainer.addGestureRecognizer(tap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: labelHeight + (labelsOnTop ? BayaanScale.ms(4) + 40 : 30))
    }

    private var labelHeight: CGFloat {
        (labelsOnTop ? 16 : 18) * textScale
    }

    private func applyLabelFont() {
        let font = UIFont.monospacedDigitSystemFont(
            ofSize: labelFontSize * textScale,
            weight: labelsOnTop ? .regular : .medium
        )
        elapsedLabel.font = font
        remainingLabel.font = font
    }

    func applyTextScale(_ scale: CGFloat) {
        guard scale != textScale else { return }
        textScale = scale
        applyLabelFont()
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    func applyStyle(primaryColor: UIColor, secondaryColor: UIColor, language: LanguageCode) {
        let langChanged = self.language != language
        self.primaryColor = primaryColor
        self.secondaryColor = secondaryColor
        self.language = language
        trackContainer.accessibilityLabel = language == .ar ? "موضع التشغيل" : "Playback Position"

        elapsedLabel.textColor = primaryColor
        remainingLabel.textColor = secondaryColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trackBgLayer.backgroundColor = primaryColor.withAlphaComponent(labelsOnTop ? 0.30 : 0.20).cgColor
        trackFillLayer.backgroundColor = primaryColor.cgColor
        thumbLayer.backgroundColor = primaryColor.cgColor
        CATransaction.commit()
        if langChanged {
            lastRenderedElapsedSec = UInt64.max
            lastRenderedRemainingSec = UInt64.max
            refreshLabels(force: true)
        }
    }

    func updateTime(positionMs: UInt64, durationMs: UInt64) {
        self.durationMs = durationMs
        self.livePositionMs = positionMs
        if !isScrubbing {
            layoutTrackLayers()
            refreshLabels(force: false)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height

        if labelsOnTop {
            // Exact `ProgressBar.tsx:98-109`: timeContainer (`~16pt` + `marginBottom: @ms(4)`) + `slider height: 40`
            let labelGap: CGFloat = BayaanScale.ms(4)
            let trackHeight: CGFloat = max(24, h - labelHeight - labelGap)
            elapsedLabel.frame = CGRect(x: 0, y: 0, width: w * 0.5, height: labelHeight)
            remainingLabel.frame = CGRect(x: w * 0.5, y: 0, width: w * 0.5, height: labelHeight)
            trackContainer.frame = CGRect(x: 0, y: labelHeight + labelGap, width: w, height: trackHeight)
        } else {
            let trackHeight: CGFloat = max(24, h - labelHeight - 2)
            trackContainer.frame = CGRect(x: 0, y: 0, width: w, height: trackHeight)
            elapsedLabel.frame = CGRect(x: 0, y: trackHeight + 2, width: w * 0.5, height: labelHeight)
            remainingLabel.frame = CGRect(x: w * 0.5, y: trackHeight + 2, width: w * 0.5, height: labelHeight)
        }

        layoutTrackLayers()
        refreshLabels(force: lastRenderedElapsedSec == UInt64.max)
    }

    private func layoutTrackLayers() {
        let w = trackContainer.bounds.width
        let h = trackContainer.bounds.height
        guard w > 0, h > 0 else { return }

        let currentMs = isScrubbing ? scrubPositionMs : livePositionMs
        let progress: CGFloat = durationMs > 0
            ? min(1.0, max(0.0, CGFloat(currentMs) / CGFloat(durationMs)))
            : 0.0
        let barHeight: CGFloat = isScrubbing ? 7.0 : 6.0
        let thumbDiameter: CGFloat = 16
        let usableWidth = max(1, w - thumbDiameter)
        let thumbCenterX = (thumbDiameter / 2) + usableWidth * progress
        let fillWidth: CGFloat = isScrubbing
            ? thumbCenterX
            : (progress > 0 ? max(barHeight, w * progress) : 0)
        let midY = h / 2

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trackBgLayer.frame = CGRect(x: 0, y: midY - barHeight / 2, width: w, height: barHeight)
        trackBgLayer.cornerRadius = barHeight / 2

        trackFillLayer.frame = CGRect(
            x: 0,
            y: midY - barHeight / 2,
            width: fillWidth,
            height: barHeight
        )
        trackFillLayer.cornerRadius = barHeight / 2
        trackFillLayer.opacity = fillWidth > 0 ? 1.0 : 0.0

        thumbLayer.frame = CGRect(
            x: thumbCenterX - thumbDiameter / 2,
            y: midY - thumbDiameter / 2,
            width: thumbDiameter,
            height: thumbDiameter
        )
        thumbLayer.cornerRadius = thumbDiameter / 2
        // Hide scrubber thumb when idle (`ProgressBar.tsx:84` & `PlayerParts.tsx:236`)
        thumbLayer.opacity = isScrubbing ? 1.0 : 0.0
        CATransaction.commit()
    }

    private func refreshLabels(force: Bool) {
        let currentMs = isScrubbing ? scrubPositionMs : livePositionMs
        let remainingMs = durationMs > currentMs ? durationMs - currentMs : 0
        let curSec = currentMs / 1000
        let remSec = remainingMs / 1000
        if force || curSec != lastRenderedElapsedSec {
            lastRenderedElapsedSec = curSec
            let text = ListeningFormatting.formatDuration(ms: currentMs, language: language)
            elapsedLabel.text = text
            trackContainer.accessibilityValue = text
        }
        if force || remSec != lastRenderedRemainingSec {
            lastRenderedRemainingSec = remSec
            let prefix = labelsOnTop ? "- " : "-"
            remainingLabel.text = prefix + ListeningFormatting.formatDuration(ms: remainingMs, language: language)
        }
    }

    private func targetMs(forPointX x: CGFloat) -> UInt64 {
        let w = max(1, trackContainer.bounds.width)
        let ratio = min(1.0, max(0.0, Double(x / w)))
        return UInt64((ratio * Double(durationMs)).rounded())
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        guard durationMs > 0 else { return }
        let target = targetMs(forPointX: gesture.location(in: trackContainer).x)
        livePositionMs = target
        layoutTrackLayers()
        refreshLabels(force: true)
        onSeekCommit?(target)
    }

    /// Only sideways drags scrub; a vertical one scrolls or closes the player.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // UIKit also asks this view about pans of its superviews, which must stay free to begin.
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, pan.view === trackContainer else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        let velocity = pan.velocity(in: trackContainer)
        return abs(velocity.x) > abs(velocity.y)
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard durationMs > 0 else { return }
        let target = targetMs(forPointX: gesture.location(in: trackContainer).x)
        switch gesture.state {
        case .began, .changed:
            isScrubbing = true
            scrubPositionMs = target
            layoutTrackLayers()
            refreshLabels(force: true)
        case .ended:
            scrubPositionMs = target
            livePositionMs = target
            isScrubbing = false
            layoutTrackLayers()
            refreshLabels(force: true)
            onSeekCommit?(target)
        case .cancelled, .failed:
            isScrubbing = false
            layoutTrackLayers()
            refreshLabels(force: true)
        default:
            break
        }
    }
}
#endif

internal struct BayaanFallbackScrubberView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let player: BayaanAudioPlayer
    let labelsOnTop: Bool
    let labelFontSize: CGFloat

    @State private var isScrubbing: Bool = false
    @State private var scrubPositionMs: Double = 0

    var body: some View {
        let durMs = max(player.timeClock.durationMs, player.effectiveDurationMs)
        let dur = max(1.0, Double(durMs))
        let currentMs = isScrubbing ? UInt64(max(0, scrubPositionMs)) : player.timeClock.positionMs
        let remainingMs = durMs > currentMs ? durMs - currentMs : 0

        VStack(spacing: 2) {
            if labelsOnTop {
                labelsRow(currentMs: currentMs, remainingMs: remainingMs)
            }
            Slider(
                value: Binding(
                    get: { isScrubbing ? scrubPositionMs : Double(player.timeClock.positionMs) },
                    set: { newVal in
                        isScrubbing = true
                        scrubPositionMs = newVal
                    }
                ),
                in: 0...dur,
                onEditingChanged: { editing in
                    if !editing {
                        player.dispatch(.seekTo(positionMs: UInt64(max(0, scrubPositionMs))))
                        isScrubbing = false
                    }
                }
            )
            .tint(theme.text)
            .accessibilityLabel(language == .ar ? "موضع التشغيل" : "Playback Position")
            .accessibilityIdentifier("player_scrubber")

            if !labelsOnTop {
                labelsRow(currentMs: currentMs, remainingMs: remainingMs)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func labelsRow(currentMs: UInt64, remainingMs: UInt64) -> some View {
        HStack {
            Text(ListeningFormatting.formatDuration(ms: currentMs, language: language))
                .foregroundStyle(theme.text)
            Spacer()
            Text((labelsOnTop ? "- " : "-") + ListeningFormatting.formatDuration(ms: remainingMs, language: language))
                .foregroundStyle(theme.textSecondary)
        }
        .font(BayaanFont.ui(size: labelFontSize, weight: labelsOnTop ? .semibold : .medium, language: language))
        .monospacedDigit()
    }
}
