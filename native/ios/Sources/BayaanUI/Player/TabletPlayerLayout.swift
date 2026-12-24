import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Exact iPad Player Metrics (`tablet/playerMetrics.ts` 1:1)

/// Unscaled point metrics for the iPad full player (`audio_contract_reference.json:825-840`):
/// - `medium (< 900pt)`: single reading column + floating `TransportCard` at bottom.
/// - `expanded (900..<1280pt)` & `large (>= 1280pt)`: leading `NowPlayingColumn` + trailing switchable pane.
public enum TabletPlayerMetrics {
    public static let expandedMinWidth: CGFloat = 900
    public static let largeMinWidth: CGFloat = 1280
    public static let readingColumnMax: CGFloat = 680
    public static let artMax: CGFloat = 420
    public static let columnChromeHeight: CGFloat = 420
    public static let topBarHeight: CGFloat = 52
    public static let wrapToolsBelowWidth: CGFloat = 500

    public static func pageMargin(windowWidth: CGFloat) -> CGFloat {
        if windowWidth >= largeMinWidth { return 40 }
        return windowWidth >= expandedMinWidth ? 32 : 24
    }

    public static func nowPlayingColumnWidth(windowWidth: CGFloat) -> CGFloat {
        (min(520, max(380, windowWidth * 0.4))).rounded()
    }

    public static func nowPlayingArtSize(
        columnWidth: CGFloat,
        margin: CGFloat,
        windowHeight: CGFloat
    ) -> CGFloat {
        floor(max(0, min(columnWidth - 2 * margin, artMax, windowHeight - columnChromeHeight)))
    }

    public static func artworkCornerRadius(size: CGFloat) -> CGFloat {
        min(20, max(8, size * 0.06))
    }
}

/// Switchable trailing pane in `TabletPlayerLayout` (`PlayerParts.tsx:53`).
public enum TabletPlayerPane: String, CaseIterable, Hashable, Sendable, Identifiable {
    case text
    case queue
    case reciters

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .text: return "Text"
        case .queue: return "Queue"
        case .reciters: return "Reciters"
        }
    }

    public func localizedTitle(
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        switch self {
        case .text:
            return BayaanPlayerStudyL10n.t("player:panes.text", engine: engine, language: language, en: "Text", ar: "النص")
        case .queue:
            return BayaanPlayerStudyL10n.t("player:panes.queue", engine: engine, language: language, en: "Queue", ar: "قائمة الانتظار")
        case .reciters:
            return BayaanPlayerStudyL10n.t("player:panes.reciters", engine: engine, language: language, en: "Reciters", ar: "القرّاء")
        }
    }
}

// MARK: - iPad Full Player Layout (`TabletPlayerLayout.tsx` 1:1)

/// Production iPad split / stacked player layout matching `TabletPlayerLayout.tsx`,
/// `NowPlayingColumn.tsx`, `TransportCard.tsx`, `PlayerParts.tsx`, and `QueuePane.tsx`:
///
/// - **Single-tree preservation invariant**: across the `900pt` expanded breakpoint (e.g. rotating an
///   11" iPad or resizing Split View), `activePane`, `showPlayedInQueue`, `selectedReciterRewayahId`,
///   and `PlayerQuranView` scroll position remain preserved in one stable view hierarchy.
/// - Immersive mode is always disabled on tablet (controls never obscure Quran text).
/// - All scrubbers and transport rows are strictly LTR even in Arabic RTL.
public struct TabletPlayerLayout: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let player: BayaanAudioPlayer
    public let engine: any BayaanEngineProtocol
    public let windowSize: CGSize
    @Binding public var showTranslation: Bool
    @Binding public var showWordByWord: Bool
    @Binding public var arabicFontSize: CGFloat
    @Binding public var followAlongUserScrolled: Bool
    public let optionsPayload: PlayerOptionsPayload
    public let onOpenSpeedSheet: () -> Void
    public let onOpenSleepTimerSheet: () -> Void
    public let onOpenRepeatStudio: () -> Void
    public let onOpenAmbientSheet: () -> Void
    public let onOpenReciterSwitcher: () -> Void
    public let onOpenFollowAlongExplainer: () -> Void
    public let onOpenMushafLayout: (() -> Void)?
    public let onOpenVerseStudy: (VerseSelectionPayload) -> Void
    public let onGoToReciter: ((String) -> Void)?
    public let onDismiss: (() -> Void)?
    /// Vertical translation of a drag down that closes the player under the finger.
    public let onInteractiveDragChanged: ((CGFloat) -> Void)?
    /// Vertical translation and velocity (pt/s) at the end of that drag.
    public let onInteractiveDragEnded: ((CGFloat, CGFloat) -> Void)?
    public let activeTranslationIds: [String]
    public let tajweedEnabled: Bool

    @State private var activePane: TabletPlayerPane
    @State private var showPlayedInQueue: Bool = false
    @State private var selectedReciterRewayahId: String?
    @State private var showAmbientPopover: Bool = false
    @State private var showDisplayPopover: Bool = false
    @State private var didLongPressRepeat = false
    /// Measured, as the card grows with the text size; starts at its height at the default size.
    @State private var transportCardHeight: CGFloat = 220
    @State private var isColumnAtTop = true
    @State private var dismissDragPhase: DismissDragPhase = .undecided
    @GestureState private var isDismissDragging = false

    private enum DismissDragPhase {
        case undecided, following, rejected
    }

    public init(
        player: BayaanAudioPlayer,
        engine: any BayaanEngineProtocol,
        windowSize: CGSize,
        startWithQueue: Bool = false,
        showTranslation: Binding<Bool>,
        showWordByWord: Binding<Bool>,
        arabicFontSize: Binding<CGFloat>,
        followAlongUserScrolled: Binding<Bool>,
        optionsPayload: PlayerOptionsPayload,
        onOpenSpeedSheet: @escaping () -> Void,
        onOpenSleepTimerSheet: @escaping () -> Void,
        onOpenRepeatStudio: @escaping () -> Void,
        onOpenAmbientSheet: @escaping () -> Void,
        onOpenReciterSwitcher: @escaping () -> Void,
        onOpenFollowAlongExplainer: @escaping () -> Void,
        onOpenMushafLayout: (() -> Void)? = nil,
        onOpenVerseStudy: @escaping (VerseSelectionPayload) -> Void,
        onGoToReciter: ((String) -> Void)? = nil,
        onDismiss: (() -> Void)? = nil,
        onInteractiveDragChanged: ((CGFloat) -> Void)? = nil,
        onInteractiveDragEnded: ((CGFloat, CGFloat) -> Void)? = nil,
        activeTranslationIds: [String] = ["saheeh"],
        tajweedEnabled: Bool = false
    ) {
        self.player = player
        self.engine = engine
        self.windowSize = windowSize
        self._activePane = State(initialValue: startWithQueue ? .queue : .text)
        self._showTranslation = showTranslation
        self._showWordByWord = showWordByWord
        self._arabicFontSize = arabicFontSize
        self._followAlongUserScrolled = followAlongUserScrolled
        self.optionsPayload = optionsPayload
        self.onOpenSpeedSheet = onOpenSpeedSheet
        self.onOpenSleepTimerSheet = onOpenSleepTimerSheet
        self.onOpenRepeatStudio = onOpenRepeatStudio
        self.onOpenAmbientSheet = onOpenAmbientSheet
        self.onOpenReciterSwitcher = onOpenReciterSwitcher
        self.onOpenFollowAlongExplainer = onOpenFollowAlongExplainer
        self.onOpenMushafLayout = onOpenMushafLayout
        self.onOpenVerseStudy = onOpenVerseStudy
        self.onGoToReciter = onGoToReciter
        self.onDismiss = onDismiss
        self.onInteractiveDragChanged = onInteractiveDragChanged
        self.onInteractiveDragEnded = onInteractiveDragEnded
        self.activeTranslationIds = activeTranslationIds
        self.tajweedEnabled = tajweedEnabled
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    private var supportsSurahControls: Bool {
        guard let track = player.currentTrackSummary else { return false }
        return track.surah != nil && track.source != .adhkar
    }

    private var hasReciter: Bool {
        supportsSurahControls && !(player.currentTrackSummary?.reciterId ?? "").isEmpty
    }

    private var resolvedPane: TabletPlayerPane {
        activePane == .reciters && !hasReciter ? .text : activePane
    }

    private var expanded: Bool {
        windowSize.width >= TabletPlayerMetrics.expandedMinWidth
    }

    private var pageMargin: CGFloat {
        TabletPlayerMetrics.pageMargin(windowWidth: windowSize.width)
    }

    private var columnWidth: CGFloat {
        TabletPlayerMetrics.nowPlayingColumnWidth(windowWidth: windowSize.width)
    }

    private var artSize: CGFloat {
        TabletPlayerMetrics.nowPlayingArtSize(
            columnWidth: columnWidth,
            margin: pageMargin,
            windowHeight: windowSize.height
        )
    }

    private var floatingCardWidth: CGFloat {
        min(max(300, windowSize.width - 2 * pageMargin), TabletPlayerMetrics.readingColumnMax)
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            theme.background
                .ignoresSafeArea()

            // Single stable HStack tree across the 900pt threshold:
            // `paneContainer` never changes structural identity when `expanded` toggles!
            HStack(spacing: 0) {
                if expanded {
                    nowPlayingColumn
                        .frame(width: columnWidth)
                        .overlay(alignment: .trailing) {
                            Rectangle()
                                .fill(theme.text.opacity(0.08))
                                .frame(width: 0.5)
                        }
                }

                paneContainer
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if !expanded {
                floatingTransportCard
                    .frame(width: floatingCardWidth)
                    .onGeometryChange(for: CGFloat.self) { geo in
                        geo.size.height
                    } action: { newHeight in
                        transportCardHeight = newHeight
                    }
                    .padding(.bottom, pageMargin)
            }

            // Floating Notices & Toasts (`PlaybackFailureNotice`, Rewayah Switch/Fallback)
            VStack {
                PlayerNoticesOverlayHost(player: player, engine: engine)
                    .padding(.top, 12)
                    .padding(.horizontal, pageMargin)
                    .frame(maxWidth: 540)
                Spacer()
            }
        }
        .onChange(of: isDismissDragging) { _, dragging in
            // A drag the system cancels never reaches `onEnded`.
            if !dragging { endDismissDrag(translationY: 0, velocityY: 0) }
        }
        .onChange(of: [player.currentTrackSummary?.reciterId, player.currentTrackSummary?.rewayahId]) {
            // The pane follows a new recitation (`TabletPlayerReciterColumn.tsx`).
            selectedReciterRewayahId = nil
        }
    }

    // MARK: - Drag Down to Close (`usePlayerDismissGesture`)

    /// The first movement decides: a drag that starts sideways, as on the scrubber, never closes the player.
    static func isDismissDrag(_ translation: CGSize) -> Bool {
        translation.height > 0 && translation.height > abs(translation.width)
    }

    /// Global coordinates, because the player moves with the finger.
    private func dismissDrag(canStart: Bool = true) -> some Gesture {
        DragGesture(minimumDistance: 16, coordinateSpace: .global)
            .updating($isDismissDragging) { _, state, _ in
                state = true
            }
            .onChanged { value in
                var phase = dismissDragPhase
                if phase == .undecided {
                    phase = canStart && Self.isDismissDrag(value.translation) ? .following : .rejected
                    dismissDragPhase = phase
                }
                guard phase == .following else { return }
                onInteractiveDragChanged?(value.translation.height)
            }
            .onEnded { value in
                endDismissDrag(translationY: value.translation.height, velocityY: value.velocity.height)
            }
    }

    private func endDismissDrag(translationY: CGFloat, velocityY: CGFloat) {
        let wasFollowing = dismissDragPhase == .following
        dismissDragPhase = .undecided
        if wasFollowing { onInteractiveDragEnded?(translationY, velocityY) }
    }

    // MARK: - Trailing Switchable Pane Container (Preserved Across 900pt Breakpoint)

    private var paneContainer: some View {
        // The player surface ignores the safe area, so the home indicator (20pt on iPad) is kept clear here.
        let bottomClearance: CGFloat = expanded ? 20 : transportCardHeight + pageMargin

        return VStack(spacing: 0) {
            // 52pt Top Bar: [CloseButton if medium] | [PaneSwitcher] | [ReadingTools if Text]
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    if !expanded {
                        circleCloseButton
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)

                paneSwitcher

                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    if resolvedPane == .text && supportsSurahControls {
                        readingTools
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .frame(height: TabletPlayerMetrics.topBarHeight)
            .padding(.horizontal, pageMargin)
            .padding(.top, 6)
            .contentShape(Rectangle())
            .highPriorityGesture(dismissDrag())

            // Pane Body capped to 680pt reading column (`READING_COLUMN_MAX`)
            Group {
                switch resolvedPane {
                case .text:
                    textPaneBody(bottomInset: bottomClearance)
                case .queue:
                    PlayerQueueListView(
                        player: player,
                        topInset: 8,
                        bottomInset: bottomClearance + 24,
                        showPlayed: $showPlayedInQueue,
                        onGoToReciter: onGoToReciter
                    )
                    .frame(maxWidth: TabletPlayerMetrics.readingColumnMax)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .reciters:
                    TabletPlayerReciterPane(
                        player: player,
                        engine: engine,
                        selectedRewayahId: $selectedReciterRewayahId,
                        bottomInset: bottomClearance,
                        onOpenAllReciters: onOpenReciterSwitcher
                    )
                    .frame(maxWidth: TabletPlayerMetrics.readingColumnMax)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func textPaneBody(bottomInset: CGFloat) -> some View {
        TabletTextPaneView(
            player: player,
            engine: engine,
            showTranslation: showTranslation,
            showWordByWord: showWordByWord,
            arabicFontSize: arabicFontSize,
            activeTranslationIds: activeTranslationIds,
            tajweedEnabled: tajweedEnabled,
            bottomInset: bottomInset,
            followAlongUserScrolled: $followAlongUserScrolled,
            onEditUploadDetails: optionsPayload.onEditDetails,
            onOpenVerseStudy: onOpenVerseStudy
        )
    }

    // MARK: - Top Bar Subcomponents

    private var circleCloseButton: some View {
        Button {
            if let onDismiss {
                onDismiss()
            } else {
                dismiss()
            }
        } label: {
            BayaanIconView(.chevronDown, size: 18, color: theme.text)
                .frame(width: 44, height: 44)
                .background(theme.text.opacity(0.06), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(BayaanPressScaleStyle())
        .accessibilityLabel(tr("player:a11y.closePlayer", en: "Close player", ar: "إغلاق المشغّل"))
        .accessibilityIdentifier("player_close_button")
    }

    private var paneSwitcher: some View {
        let panes: [TabletPlayerPane] = hasReciter ? [.text, .queue, .reciters] : [.text, .queue]
        return HStack(spacing: 2) {
            ForEach(panes) { pane in
                let isSelected = resolvedPane == pane
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        activePane = pane
                    }
                } label: {
                    Text(pane.localizedTitle(engine: engine, language: language))
                        .font(BayaanFont.ui(size: 14.5, weight: .semibold, language: language))
                        .foregroundStyle(isSelected ? theme.text : theme.textSecondary)
                        .padding(.horizontal, 16)
                        .frame(height: 30)
                        .background(
                            isSelected ? theme.background : Color.clear,
                            in: Capsule()
                        )
                        .shadow(color: isSelected ? Color.black.opacity(0.08) : .clear, radius: 4, y: 1)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("tablet_pane_\(pane.rawValue)")
            }
        }
        .padding(3)
        .frame(height: 36)
        .background(theme.text.opacity(0.06), in: Capsule())
    }

    private var readingTools: some View {
        let followAvail = supportsSurahControls && player.isFollowAlongAvailable
        let followLocked = followAvail && player.followAlongEnabled && !followAlongUserScrolled

        return HStack(spacing: 8) {
            tabletToolButton(
                selected: followLocked,
                dimmed: !followAvail,
                accessibilityLabel: tr("player:a11y.followAlong", en: "Follow along", ar: "المتابعة مع التلاوة"),
                identifier: "player_follow_along_button"
            ) { color in
                BayaanIconView(.locate, size: 20, color: color)
            } action: {
                handleFollowAlongTap()
            }

            tabletToolButton(
                selected: showDisplayPopover,
                accessibilityLabel: tr("player:a11y.displayOptions", en: "Display options", ar: "خيارات العرض"),
                identifier: "player_display_options_button"
            ) { color in
                MaterialFormatSizeIcon(size: 22, color: color)
            } action: {
                if let onOpenMushafLayout {
                    onOpenMushafLayout()
                } else {
                    showDisplayPopover.toggle()
                }
            }
            .popover(isPresented: $showDisplayPopover, arrowEdge: .top) {
                ScrollView(showsIndicators: false) {
                    PlayerDisplayOptionsContent(
                        showTranslation: $showTranslation,
                        showWordByWord: $showWordByWord,
                        arabicFontSize: $arabicFontSize,
                        engine: engine
                    )
                    .padding(20)
                }
                .frame(width: 400, height: (windowSize.height * 0.7).rounded())
                .background(theme.background)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
            }
        }
    }

    // MARK: - Leading `NowPlayingColumn` (>= 900pt)

    /// `nil` when there is no page to open, as for an upload tagged with the user's own reciter.
    private var openableReciterId: String? {
        guard hasReciter, onGoToReciter != nil,
              let track = player.currentTrackSummary,
              let reciterId = track.reciterId
        else { return nil }
        if track.id.hasPrefix("upload-"), (try? engine.reciter(id: reciterId)) == nil { return nil }
        return reciterId
    }

    private func goToCurrentReciter() {
        guard let reciterId = openableReciterId else { return }
        onGoToReciter?(reciterId)
    }

    private var nowPlayingColumn: some View {
        let track = player.currentTrackSummary
        let isLoved = track.map { player.isTrackLoved($0.id) } ?? false
        let resolvedChip = rewayahChipLabel(for: track)
        let canSwitchReciter = supportsSurahControls
        let canOpenReciter = openableReciterId != nil
        let displayTitle = track.map {
            BayaanPlayerStudyL10n.localizedTrackTitle($0, engine: engine, language: language)
        } ?? tr("common:status.empty", en: "Nothing here yet", ar: "لا يوجد شيء هنا بعد")
        let displayArtist = track.map {
            BayaanPlayerStudyL10n.localizedTrackArtist($0, engine: engine, language: language)
        } ?? tr("sheets:selectReciter.title", en: "Select Reciter", ar: "اختيار القارئ")
        let artworkLabel = BayaanPlayerStudyL10n.tWith(
            "player:a11y.nowPlaying",
            params: [
                TranslationParam(key: "title", value: displayTitle),
                TranslationParam(key: "artist", value: displayArtist),
            ],
            engine: engine,
            language: language,
            en: "{{title}}, {{artist}}",
            ar: "{{title}}، {{artist}}"
        )
        let openReciterHint = canOpenReciter
            ? tr("player:a11y.openReciter", en: "Opens the reciter's profile", ar: "يفتح صفحة القارئ")
            : ""

        return VStack(spacing: 0) {
            HStack {
                circleCloseButton
                Spacer()
            }
            .frame(height: TabletPlayerMetrics.topBarHeight)
            .padding(.horizontal, pageMargin)
            .padding(.top, 6)
            .contentShape(Rectangle())
            .highPriorityGesture(dismissDrag())

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 12)

                    if artSize >= 96 {
                        Button {
                            goToCurrentReciter()
                        } label: {
                            PlayerReciterArtwork(
                                track: track,
                                size: artSize,
                                cornerRadius: TabletPlayerMetrics.artworkCornerRadius(size: artSize)
                            )
                            .shadow(
                                color: Color.black.opacity(theme.isDarkMode ? 0.40 : 0.18),
                                radius: 22,
                                y: 8
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canOpenReciter)
                        .accessibilityLabel(artworkLabel)
                        .accessibilityHint(openReciterHint)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 22)
                    }

                    // Title + Reciter + Love + More
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(displayTitle)
                                .font(BayaanFont.ui(size: 22, weight: .bold, language: language))
                                .foregroundStyle(theme.text)
                                .lineLimit(2)

                            Button {
                                goToCurrentReciter()
                            } label: {
                                Text(displayArtist)
                                    .font(BayaanFont.ui(size: 15, weight: .medium, language: language))
                                    .foregroundStyle(theme.textSecondary)
                                    .lineLimit(1)
                            }
                            .buttonStyle(.plain)
                            .disabled(!canOpenReciter)
                            .accessibilityHint(openReciterHint)
                            .accessibilityIdentifier("player_reciter_name_button")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 8) {
                            loveCircleButton(isLoved: isLoved)
                            moreOptionsCircleButton
                        }
                    }

                    if let chip = resolvedChip, !chip.isEmpty {
                        Button {
                            guard canSwitchReciter else { return }
                            onOpenReciterSwitcher()
                        } label: {
                            Text(chip)
                                .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                                .foregroundStyle(theme.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(theme.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSwitchReciter)
                        .accessibilityIdentifier("player_reciter_switcher_button")
                        .padding(.top, 8)
                    }

                    // Forced-LTR Scrubber
                    scrubberView
                        .padding(.top, 16)
                        .padding(.bottom, 6)

                    // Forced-LTR Spread Transport Row
                    transportRow(spread: true)
                        .padding(.vertical, 4)

                    // Listening Tools Row: [Speed, Repeat] ... [Sleep, Ambient]
                    HStack {
                        HStack(spacing: 8) {
                            speedToolControl
                            repeatToolControl
                        }
                        Spacer()
                        HStack(spacing: 8) {
                            sleepTimerToolControl
                            ambientToolControl
                        }
                    }
                    .padding(.top, 16)

                    Spacer(minLength: 20)
                }
                .padding(.horizontal, pageMargin)
                .frame(minHeight: max(360, windowSize.height - TabletPlayerMetrics.topBarHeight - 36))
                .onGeometryChange(for: Bool.self) { geo in
                    geo.frame(in: .scrollView).minY > -1
                } action: { atTop in
                    isColumnAtTop = atTop
                }
            }
            // Pulled down from its top, the column closes the player instead of bouncing.
            .scrollDisabled(dismissDragPhase == .following)
            .simultaneousGesture(dismissDrag(canStart: isColumnAtTop))
        }
    }

    // MARK: - Floating `TransportCard` (< 900pt Medium Tablet)

    private var floatingTransportCard: some View {
        let track = player.currentTrackSummary
        let isLoved = track.map { player.isTrackLoved($0.id) } ?? false
        let chip = rewayahChipLabel(for: track)
        let canSwitchReciter = supportsSurahControls
        let displayTitle = track.map {
            BayaanPlayerStudyL10n.localizedTrackTitle($0, engine: engine, language: language)
        } ?? tr("common:status.empty", en: "Nothing here yet", ar: "لا يوجد شيء هنا بعد")
        let subtitle: String = {
            let artist = track.map {
                BayaanPlayerStudyL10n.localizedTrackArtist($0, engine: engine, language: language)
            } ?? tr("sheets:selectReciter.title", en: "Select Reciter", ar: "اختيار القارئ")
            if let chip, !chip.isEmpty { return "\(artist) · \(chip)" }
            if let track, track.source == .adhkar {
                let extra = (!track.subtitle.isEmpty && track.subtitle != track.title && track.subtitle != track.artist)
                    ? track.subtitle
                    : tr("common:terms.adhkar", en: "Adhkar", ar: "الأذكار")
                return artist == extra ? artist : "\(artist) · \(extra)"
            }
            return artist
        }()
        let wrapTools = (floatingCardWidth - 32) < TabletPlayerMetrics.wrapToolsBelowWidth

        return VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    goToCurrentReciter()
                } label: {
                    HStack(spacing: 12) {
                        PlayerReciterArtwork(track: track, size: 64, cornerRadius: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(displayTitle)
                                .font(BayaanFont.ui(size: 17, weight: .bold, language: language))
                                .foregroundStyle(theme.text)
                                .lineLimit(1)
                            Text(subtitle)
                                .font(BayaanFont.ui(size: 13, weight: .medium, language: language))
                                .foregroundStyle(theme.textSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canSwitchReciter)

                loveCircleButton(isLoved: isLoved)
                moreOptionsCircleButton
            }
            // High priority so that a drag cancels the button it started on.
            .highPriorityGesture(dismissDrag())

            scrubberView
                .simultaneousGesture(dismissDrag())

            if wrapTools {
                VStack(spacing: 8) {
                    transportRow(spread: false)
                    HStack {
                        HStack(spacing: 8) {
                            speedToolControl
                            repeatToolControl
                        }
                        Spacer()
                        HStack(spacing: 8) {
                            sleepTimerToolControl
                            ambientToolControl
                        }
                    }
                }
                .contentShape(Rectangle())
                .highPriorityGesture(dismissDrag())
            } else {
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        speedToolControl
                        repeatToolControl
                    }
                    Spacer(minLength: 8)
                    transportRow(spread: false)
                    Spacer(minLength: 8)
                    HStack(spacing: 8) {
                        sleepTimerToolControl
                        ambientToolControl
                    }
                }
                .contentShape(Rectangle())
                .highPriorityGesture(dismissDrag())
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .bayaanGlassSurface(
            in: RoundedRectangle(cornerRadius: 20, style: .continuous),
            interactive: false
        )
        .shadow(color: Color.black.opacity(theme.isDarkMode ? 0.40 : 0.12), radius: 24, y: 8)
    }

    // MARK: - Shared Scrubber, Transport & Listening Tool Controls

    private var scrubberView: some View {
        TabletLiveScrubberView(player: player)
    }

    private func transportRow(spread: Bool) -> some View {
        let isLoading = player.currentPlaybackStatus == .loading
        let showSpinner = player.showBufferingSpinner
        let canNext = player.capabilities.canNext && !isLoading
        let isPlaying = player.isActivelyPlaying || isLoading
        let fifteenDigits = ListeningFormatting.localizeDigits("15", language: language)
        let skipBackLabel = BayaanPlayerStudyL10n.tWith(
            "player:a11y.skipBack",
            params: [TranslationParam(key: "seconds", value: fifteenDigits)],
            engine: engine,
            language: language,
            en: "Back {{seconds}} seconds",
            ar: "رجوع {{seconds}} ثانية"
        )
        let skipForwardLabel = BayaanPlayerStudyL10n.tWith(
            "player:a11y.skipForward",
            params: [TranslationParam(key: "seconds", value: fifteenDigits)],
            engine: engine,
            language: language,
            en: "Forward {{seconds}} seconds",
            ar: "تقديم {{seconds}} ثانية"
        )

        return HStack(spacing: spread ? 0 : 8) {
            Button {
                player.skipBackward15()
            } label: {
                PlayerSeekBadgeGlyph(
                    forward: false,
                    color: isLoading ? theme.textSecondary.opacity(0.45) : theme.text,
                    language: language,
                    isTablet: true
                )
                .frame(width: 48, height: 48)
                .background(theme.text.opacity(0.001))
                .contentShape(Rectangle())
            }
            .buttonStyle(BayaanPressScaleStyle())
            .disabled(isLoading)
            .accessibilityLabel(skipBackLabel)
            .accessibilityIdentifier("player_seek_back_15")

            if spread { Spacer(minLength: 4) }

            Button {
                player.dispatch(.skipPrevious)
            } label: {
                BayaanIconView(
                    .previous,
                    size: 22,
                    color: isLoading ? theme.textSecondary.opacity(0.35) : theme.text
                )
                .frame(width: 48, height: 48)
                .background(theme.text.opacity(0.001))
                .contentShape(Rectangle())
            }
            .buttonStyle(BayaanPressScaleStyle())
            .disabled(isLoading)
            .accessibilityLabel(tr("player:a11y.previous", en: "Previous", ar: "السابق"))
            .accessibilityIdentifier("player_prev_button")

            if spread { Spacer(minLength: 4) }

            Button {
                guard !isLoading else { return }
                player.dispatch(isPlaying ? .pause : .play)
            } label: {
                Group {
                    if showSpinner {
                        ProgressView().tint(theme.text)
                    } else {
                        BayaanIconView(isPlaying ? .pause : .play, size: 30, color: theme.text)
                    }
                }
                .frame(width: 64, height: 64)
                .background(theme.text.opacity(0.001), in: Circle())
                .contentShape(Circle())
            }
            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.92))
            .disabled(isLoading)
            .accessibilityLabel(
                isPlaying
                    ? tr("common:actions.pause", en: "Pause", ar: "إيقاف مؤقت")
                    : tr("common:actions.play", en: "Play", ar: "تشغيل")
            )
            .accessibilityIdentifier("player_play_pause_button")

            if spread { Spacer(minLength: 4) }

            Button {
                player.dispatch(.skipNext)
            } label: {
                BayaanIconView(
                    .next,
                    size: 22,
                    color: canNext ? theme.text : theme.textSecondary.opacity(0.35)
                )
                .frame(width: 48, height: 48)
                .background(theme.text.opacity(0.001))
                .contentShape(Rectangle())
            }
            .buttonStyle(BayaanPressScaleStyle())
            .disabled(!canNext)
            .accessibilityLabel(tr("player:a11y.next", en: "Next", ar: "التالي"))
            .accessibilityIdentifier("player_next_button")

            if spread { Spacer(minLength: 4) }

            Button {
                player.skipForward15()
            } label: {
                PlayerSeekBadgeGlyph(
                    forward: true,
                    color: isLoading ? theme.textSecondary.opacity(0.45) : theme.text,
                    language: language,
                    isTablet: true
                )
                .frame(width: 48, height: 48)
                .background(theme.text.opacity(0.001))
                .contentShape(Rectangle())
            }
            .buttonStyle(BayaanPressScaleStyle())
            .disabled(isLoading)
            .accessibilityLabel(skipForwardLabel)
            .accessibilityIdentifier("player_seek_forward_15")
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private var speedToolControl: some View {
        let speedChanged = abs(player.currentPlaybackRate - 1.0) > 0.01
        let tint = speedChanged ? theme.primary : theme.text
        let fill = speedChanged ? theme.primary.opacity(0.12) : theme.text.opacity(0.001)

        return PlaybackSpeedMenu(
            player: player,
            engine: engine,
            onOpenSheet: onOpenSpeedSheet
        ) {
            Text(PlaybackSpeedSheet.formattedSpeed(player.currentPlaybackRate, engine: engine))
                .font(BayaanFont.ui(size: 14, weight: .bold, language: language))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .background(fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
        }
    }

    private var repeatToolControl: some View {
        let repeatActive = player.currentRepeatMode != .off || player.repeatStudio.isActive
        let tint = repeatActive ? theme.primary : theme.text
        let fill = repeatActive ? theme.primary.opacity(0.12) : theme.text.opacity(0.001)
        let allowRepeatStudio = supportsSurahControls

        return Button {
            // The button also fires when the finger lifts after a long press.
            guard !didLongPressRepeat else {
                didLongPressRepeat = false
                return
            }
            player.cycleRepeatMode()
        } label: {
            BayaanIconView(
                player.currentRepeatMode == .one ? .repeatOne : .repeat,
                size: 20,
                color: tint
            )
            .frame(width: 44, height: 44)
            .background(fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45)
                .onChanged { _ in didLongPressRepeat = false }
                .onEnded { _ in
                    guard allowRepeatStudio else { return }
                    didLongPressRepeat = true
                    onOpenRepeatStudio()
                }
        )
        .buttonStyle(BayaanPressScaleStyle())
        .accessibilityLabel(tr("player:a11y.repeat", en: "Repeat", ar: "التكرار"))
        .accessibilityValue(FullPlayerView.repeatModeValue(player.currentRepeatMode, engine: engine, language: language))
        .accessibilityHint(
            allowRepeatStudio
                ? tr("sheets:repeat.title", en: "Repeat Settings", ar: "إعدادات التكرار")
                : ""
        )
        .accessibilityIdentifier("player_repeat_button")
    }

    private var sleepTimerToolControl: some View {
        let active = player.isSleepTimerActive
        let tint = active ? theme.primary : theme.text
        let fill = active ? theme.primary.opacity(0.12) : theme.text.opacity(0.001)

        return SleepTimerMenu(
            player: player,
            onOpenSheet: onOpenSleepTimerSheet
        ) {
            BayaanIconView(.timer, size: 20, color: tint, filled: active)
                .frame(width: 44, height: 44)
                .background(fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
        }
    }

    private var ambientToolControl: some View {
        let hasSelectedSound = player.ambientMixer.selectedTrack != nil
        return tabletToolButton(
            selected: hasSelectedSound,
            accessibilityLabel: tr("player:a11y.ambient", en: "Ambient sounds", ar: "أصوات محيطة"),
            identifier: "player_ambient_button"
        ) { color in
            BayaanIconView(.ambient, size: 20, color: color, filled: hasSelectedSound)
        } action: {
            showAmbientPopover.toggle()
        }
        .popover(isPresented: $showAmbientPopover, arrowEdge: .bottom) {
            AmbientMixerPanelContent(
                mixer: player.ambientMixer,
                isPopoverLayout: true,
                isMainActivelyPlaying: {
                    player.isActivelyPlaying || player.currentPlaybackStatus == .loading
                }
            )
            .frame(width: 380)
            .background(theme.background)
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        .onChange(of: showAmbientPopover) { wasOpen, isOpen in
            if wasOpen && !isOpen {
                player.ambientMixer.stopSamplingIfMainIdle(
                    isMainActivelyPlaying: player.isActivelyPlaying || player.currentPlaybackStatus == .loading
                )
            }
        }
    }

    private func loveCircleButton(isLoved: Bool) -> some View {
        Button {
            player.toggleLoveCurrentTrack()
        } label: {
            BayaanIconView(
                .heart,
                size: 20,
                color: isLoved ? theme.error : theme.text,
                filled: isLoved
            )
            .frame(width: 44, height: 44)
            .background(theme.text.opacity(0.06), in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(BayaanPressScaleStyle())
        .accessibilityLabel(
            isLoved
                ? tr("sheets:options.removeFromLoved", en: "Remove from Loved", ar: "إزالة من المحبّبة")
                : tr("sheets:options.addToLoved", en: "Add to Loved", ar: "إضافة إلى المحبّبة")
        )
        .accessibilityIdentifier("player_love_button")
    }

    private var moreOptionsCircleButton: some View {
        PlayerOptionsMenu(
            payload: optionsPayload,
            accessibilityIdentifier: "player_options_button"
        ) {
            BayaanIconView(.moreHorizontal, size: 20, color: theme.text)
                .frame(width: 44, height: 44)
                .background(theme.text.opacity(0.06), in: Circle())
                .contentShape(Circle())
        }
    }

    private func tabletToolButton<Icon: View>(
        selected: Bool = false,
        dimmed: Bool = false,
        accessibilityLabel: String,
        identifier: String,
        @ViewBuilder icon: (Color) -> Icon,
        action: @escaping () -> Void
    ) -> some View {
        // Exact `PlayerParts.tsx:65-73` (`useToolColors`): `theme.colors.primary` + `alpha(0.12)`
        let glyph = selected ? theme.primary : theme.text
        let fill = selected ? theme.primary.opacity(0.12) : theme.text.opacity(0.001)
        return Button(action: action) {
            icon(glyph)
                .frame(width: 44, height: 44)
                .background(fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
                .opacity(dimmed ? 0.35 : 1.0)
        }
        .buttonStyle(BayaanPressScaleStyle())
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private func handleFollowAlongTap() {
        if !player.isFollowAlongAvailable {
            onOpenFollowAlongExplainer()
            return
        }
        if followAlongUserScrolled {
            followAlongUserScrolled = false
            player.followAlongEnabled = true
        } else {
            player.followAlongEnabled.toggle()
        }
    }

    private func rewayahChipLabel(for track: AudioTrack?) -> String? {
        guard let track, track.surah != nil, track.source != .adhkar else { return nil }
        let resolved = player.resolvedRewayah(for: track)
        guard PlayerTrackMetadataHelper.namesRewayah(resolved) else { return nil }
        return PlayerTrackMetadataHelper.tabletRewayahChip(
            shortLabel: resolved.shortLabel,
            track: track,
            engine: engine,
            rewayah: resolved.rewayah,
            language: language
        )
    }
}

// MARK: - Embedded iPad Reciters Pane (`TabletPlayerReciterColumn`)

/// Chip, queue and menu rules of the iPad Reciters pane (`TabletPlayerReciterColumn.tsx`).
@MainActor
enum TabletReciterPaneQueue {
    /// Hafs Murattal first, in the order of the reciter page's rewayah tabs (`sortRewayat`).
    static func profileStreams(of reciter: CatalogReciter, engine: any BayaanEngineProtocol) -> [CatalogRewayatStream] {
        (try? engine.sortReciterRewayatForProfile(reciterId: reciter.id)) ?? reciter.rewayat
    }

    /// "Hafs · Murattal" (`rewayatLabel`). The number in a style such as "murattal 2" is all that
    /// tells some recordings apart.
    static func chipLabel(
        for stream: CatalogRewayatStream,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        let rewayah = BayaanPlayerStudyL10n.localizedStreamName(stream, engine: engine, language: language)
        let word = stream.rawStyle.prefix { !$0.isNumber }
        let number = String(stream.rawStyle.dropFirst(word.count))
        let trimmedWord = word.trimmingCharacters(in: .whitespaces)
        guard !trimmedWord.isEmpty else {
            let style = M5Formatting.localizedRecitationStyle(stream.style, engine: engine, language: language)
            return "\(rewayah) · \(style)"
        }
        var style = M5Formatting.localizedRecitationStyleRaw(trimmedWord, engine: engine, language: language)
        if !number.isEmpty {
            style += " " + ListeningFormatting.localizeDigits(number, language: language)
        }
        return "\(rewayah) · \(style)"
    }

    /// An empty `surahList` means the recitation is complete.
    static func availableSurahs(_ surahs: [SurahMeta], in stream: CatalogRewayatStream) -> [SurahMeta] {
        guard !stream.surahList.isEmpty else { return surahs }
        let available = Set(stream.surahList)
        return surahs.filter { available.contains($0.id) }
    }

    /// Tracks for the tapped surah, the ones listed after it, then the ones listed before it.
    static func tracks(
        startingAt surah: SurahMeta,
        in orderedSurahs: [SurahMeta],
        reciter: CatalogReciter,
        stream: CatalogRewayatStream,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> [AudioTrack] {
        guard let start = orderedSurahs.firstIndex(where: { $0.id == surah.id }) else { return [] }
        let reordered = Array(orderedSurahs[start...]) + Array(orderedSurahs[..<start])
        let artist = M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)
        return reordered.compactMap { item -> AudioTrack? in
            guard let url = try? engine.buildSurahAudioUrlFromServer(
                serverUrl: stream.serverUrl,
                rewayatId: stream.id,
                surah: item.id
            ) else { return nil }
            return AudioTrack(
                id: "\(reciter.id)-\(stream.id)-\(item.id)",
                source: .main,
                title: M5Formatting.surahDisplayName(item, language: language),
                subtitle: stream.displayName,
                artist: artist,
                artworkUrl: reciter.imageUrl,
                url: url,
                durationMs: UInt64(item.versesCount) * 8_000,
                surah: item.id,
                ayah: 1,
                reciterId: reciter.id,
                rewayahId: stream.id
            )
        }
    }

    /// Same rule as the engine's `isLovedRecitation`: a surah loved without a rewayah counts for each.
    static func lovedSurahs(_ favorites: [FavoriteSurahRecord], reciterId: String, rewayatId: String) -> Set<UInt16> {
        let loved = favorites.filter { favorite in
            let savedRewayat = favorite.rewayatId ?? ""
            return favorite.reciterId == reciterId
                && (savedRewayat.isEmpty || savedRewayat == rewayatId)
                && (favorite.userRecitationId ?? "").isEmpty
        }
        return Set(loved.map(\.surahNumber))
    }

    /// The player's options, with Love first as in the menu of a surah row (`surahOptions.tsx`).
    static func surahMenu(_ payload: PlayerOptionsPayload) -> OptionsMenuModel {
        let model = payload.buildMenuModel()
        let love = model.entries.filter { $0.id == "love" }
        let rest = model.entries.filter { $0.id != "love" }
        return OptionsMenuModel(title: model.title, subtitle: model.subtitle, entries: love + rest, onSelect: model.onSelect)
    }
}

private struct TabletPlayerReciterPane: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    let player: BayaanAudioPlayer
    let engine: any BayaanEngineProtocol
    @Binding var selectedRewayahId: String?
    let bottomInset: CGFloat
    let onOpenAllReciters: () -> Void

    @State private var lovedSurahIds: Set<UInt16> = []

    private var activeReciter: CatalogReciter? {
        guard let reciterId = player.currentTrackSummary?.reciterId, !reciterId.isEmpty else {
            return nil
        }
        return (try? engine.reciter(id: reciterId)) ?? nil
    }

    private var resolvedStream: CatalogRewayatStream? {
        guard let reciter = activeReciter else { return nil }
        if let selectedRewayahId, let match = reciter.rewayat.first(where: { $0.id == selectedRewayahId }) {
            return match
        }
        if let trackRewayah = player.currentTrackSummary?.rewayahId,
           let match = reciter.rewayat.first(where: { $0.id == trackRewayah }) {
            return match
        }
        return TabletReciterPaneQueue.profileStreams(of: reciter, engine: engine).first
    }

    private func play(_ surah: SurahMeta, in orderedSurahs: [SurahMeta]) {
        guard let reciter = activeReciter, let stream = resolvedStream else {
            player.playSurah(surah)
            return
        }
        let tracks = TabletReciterPaneQueue.tracks(
            startingAt: surah,
            in: orderedSurahs,
            reciter: reciter,
            stream: stream,
            engine: engine,
            language: language
        )
        guard tracks.first?.surah == surah.id else { return }
        player.playPlaylist(tracks: tracks, startIndex: 0, autoPlay: true)
        player.loadLiveTimestamps(
            rewayahId: stream.id,
            surah: surah.id,
            reciterRewayahName: stream.displayName.isEmpty ? stream.rawName : stream.displayName
        )
    }

    // MARK: - Surah Options (`surahOptions.tsx`, without Go to Reciter)

    private func refreshLovedSurahs() {
        guard let reciter = activeReciter, let stream = resolvedStream else {
            lovedSurahIds = []
            return
        }
        lovedSurahIds = TabletReciterPaneQueue.lovedSurahs(
            (try? engine.listFavoriteSurahs()) ?? [],
            reciterId: reciter.id,
            rewayatId: stream.id
        )
    }

    private func toggleLoved(_ surah: SurahMeta, reciter: CatalogReciter, stream: CatalogRewayatStream) {
        _ = try? engine.toggleLovedRecitation(
            surahNumber: surah.id,
            reciterId: reciter.id,
            rewayatId: stream.id,
            userRecitationId: nil,
            nowMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        player.refreshLovedTracksFromEngine()
        refreshLovedSurahs()
    }

    private func activeDownload(
        of surah: SurahMeta,
        reciter: CatalogReciter,
        stream: CatalogRewayatStream
    ) -> DownloadStatusModel? {
        player.downloadExecutor?.tasks.values.first {
            ($0.state == .downloading || $0.state == .pending || $0.state == .verifying)
                && BayaanDownloadExecutor.matchesSurahTask($0, reciterId: reciter.id, rewayatId: stream.id, surah: surah.id)
        }
    }

    /// The rule playback uses, so that Download never fetches a second copy of a file that already plays.
    private func isDownloaded(_ surah: SurahMeta, reciter: CatalogReciter, stream: CatalogRewayatStream) -> Bool {
        guard let executor = player.downloadExecutor else { return false }
        return BayaanAudioURLResolver.resolveOfflineSurahURL(
            surah: surah.id,
            reciterId: reciter.id,
            rewayatId: stream.id,
            unkeyedRewayatId: reciter.rewayat.first?.id,
            documentsDirectory: executor.documentsDirectory
        ) != nil
    }

    /// Through the tracker of the reciter page: it reports offline taps, and failures after the pane has closed.
    private func download(_ surah: SurahMeta, reciter: CatalogReciter, stream: CatalogRewayatStream) {
        guard let executor = player.downloadExecutor else { return }
        ReciterDownloadTracker.shared.startSurah(
            executor: executor,
            onFailure: { [player, engine, language] isOffline in
                player.postNotice(
                    ReciterDownloadText.failureNotice(
                        surah: surah,
                        isOffline: isOffline,
                        engine: engine,
                        language: language
                    )
                )
            },
            download: {
                try executor.downloadSurah(
                    serverUrl: stream.serverUrl,
                    reciterId: reciter.id,
                    rewayatId: stream.id,
                    surah: surah.id
                )
            }
        )
    }

    private func addToCollection(_ surah: SurahMeta, reciter: CatalogReciter, stream: CatalogRewayatStream) {
        let url = try? engine.buildSurahAudioUrlFromServer(
            serverUrl: stream.serverUrl,
            rewayatId: stream.id,
            surah: surah.id
        )
        let item = PlaylistTrackItem(
            surahId: surah.id,
            surahName: M5Formatting.surahDisplayName(surah, language: language),
            reciterId: reciter.id,
            reciterName: M5Formatting.reciterDisplayName(reciter, engine: engine, language: language),
            rewayahId: stream.id,
            audioUrl: url ?? ""
        )
        sheetCoordinator?.present(.selectPlaylist(track: item), replaceActive: true)
    }

    private func share(_ surah: SurahMeta, reciter: CatalogReciter, stream: CatalogRewayatStream) {
        let title = BayaanPlayerStudyL10n.tWith(
            "sheets:options.shareListenSurah",
            params: [
                TranslationParam(key: "surah", value: M5Formatting.surahDisplayName(surah, language: language)),
                TranslationParam(key: "appName", value: BayaanPlayerStudyL10n.appName(language: language)),
            ],
            engine: engine,
            language: language,
            en: "Listen to {{surah}} on {{appName}}",
            ar: "استمع إلى سورة {{surah}} على {{appName}}"
        )
        let url = engine.shareRecitationUrl(
            reciterSlug: reciter.slug,
            surahNum: surah.id,
            rewayahId: stream.id,
            timestampSec: nil
        )
        BayaanSystemSharePresenter.presentURL(url, title: title)
    }

    private func showInfo(_ surah: SurahMeta) {
        let title = M5Formatting.surahDisplayName(surah, language: language)
        sheetCoordinator?.present(
            .surahOptions(
                model: OptionsMenuModel(title: title, entries: [], onSelect: { _ in }),
                surahInfo: surah,
                showInfoInitially: true
            ),
            replaceActive: true
        )
    }

    private func surahMenu(
        _ surah: SurahMeta,
        reciter: CatalogReciter,
        stream: CatalogRewayatStream,
        isDownloaded: Bool,
        activeDownload: DownloadStatusModel?
    ) -> OptionsMenuModel {
        let canPresent = sheetCoordinator != nil
        return TabletReciterPaneQueue.surahMenu(
            PlayerOptionsPayload(
                surah: surah,
                reciterId: reciter.id,
                rewayatId: stream.id,
                isLoved: lovedSurahIds.contains(surah.id),
                isDownloaded: isDownloaded,
                isDownloading: activeDownload != nil,
                downloadProgress: activeDownload?.progress ?? 0,
                onDownload: { download(surah, reciter: reciter, stream: stream) },
                onAddToCollection: canPresent ? { addToCollection(surah, reciter: reciter, stream: stream) } : nil,
                onToggleLove: { toggleLoved(surah, reciter: reciter, stream: stream) },
                onShare: reciter.slug.isEmpty ? nil : { share(surah, reciter: reciter, stream: stream) },
                onLearnAboutSurah: canPresent ? { showInfo(surah) } : nil,
                engine: engine,
                language: language
            )
        )
    }

    private func optionsButton(
        _ surah: SurahMeta,
        reciter: CatalogReciter,
        stream: CatalogRewayatStream,
        isDownloaded: Bool,
        activeDownload: DownloadStatusModel?
    ) -> some View {
        let label = BayaanPlayerStudyL10n.tWith(
            "player:queue.moreFor",
            params: [TranslationParam(key: "title", value: M5Formatting.surahDisplayName(surah, language: language))],
            engine: engine,
            language: language,
            en: "More options for {{title}}",
            ar: "خيارات إضافية لـ {{title}}"
        )
        let model = surahMenu(
            surah,
            reciter: reciter,
            stream: stream,
            isDownloaded: isDownloaded,
            activeDownload: activeDownload
        )
        return OptionsMenuView(
            model: model,
            accessibilityLabel: label,
            accessibilityIdentifier: "tablet_reciter_surah_options_\(surah.id)"
        ) {
            BayaanIconView(.moreHorizontal, size: 17, color: theme.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
    }

    // MARK: - Rewayah Chips

    private func rewayahChips(_ streams: [CatalogRewayatStream], selectedId: String?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(streams) { stream in
                    rewayahChip(stream, isSelected: stream.id == selectedId)
                }
            }
        }
    }

    private func rewayahChip(_ stream: CatalogRewayatStream, isSelected: Bool) -> some View {
        Button {
            selectedRewayahId = stream.id
        } label: {
            Text(TabletReciterPaneQueue.chipLabel(for: stream, engine: engine, language: language))
                .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                .foregroundStyle(isSelected ? theme.background : theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(isSelected ? theme.text : theme.text.opacity(0.06), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Surah Rows

    private func surahRow(
        _ surah: SurahMeta,
        in surahs: [SurahMeta],
        reciter: CatalogReciter?,
        stream: CatalogRewayatStream?
    ) -> some View {
        let isCurrent = player.currentTrackSummary?.surah == surah.id
        let running: DownloadStatusModel?
        let hasFile: Bool
        if let reciter, let stream {
            running = activeDownload(of: surah, reciter: reciter, stream: stream)
            hasFile = isDownloaded(surah, reciter: reciter, stream: stream)
        } else {
            running = nil
            hasFile = false
        }
        return HStack(spacing: 0) {
            Button {
                play(surah, in: surahs)
            } label: {
                surahRowLabel(surah, isCurrent: isCurrent, isDownloaded: hasFile, activeDownload: running)
            }
            .buttonStyle(.plain)

            if let reciter, let stream {
                optionsButton(surah, reciter: reciter, stream: stream, isDownloaded: hasFile, activeDownload: running)
            }
        }
        .background(
            isCurrent ? theme.readableAccent().opacity(0.10) : theme.text.opacity(0.03),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    private func surahRowLabel(
        _ surah: SurahMeta,
        isCurrent: Bool,
        isDownloaded: Bool,
        activeDownload: DownloadStatusModel?
    ) -> some View {
        HStack(spacing: 12) {
            Text(ListeningFormatting.localizeDigits("\(surah.id)", language: language))
                .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                .foregroundStyle(isCurrent ? theme.readableAccent() : theme.textSecondary)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(M5Formatting.surahDisplayName(surah, language: language))
                        .font(BayaanFont.ui(size: 15, weight: isCurrent ? .bold : .semibold, language: language))
                        .foregroundStyle(isCurrent ? theme.readableAccent() : theme.text)
                    if lovedSurahIds.contains(surah.id) {
                        M5FeatherIconView(.heart, size: 13, color: theme.text, filled: true)
                    }
                }
                HStack(spacing: 4) {
                    if let activeDownload {
                        M5CircularProgressRing(
                            progress: activeDownload.progress,
                            size: 12,
                            strokeWidth: 1.5,
                            color: theme.textSecondary
                        )
                    } else if isDownloaded {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.textSecondary)
                            .accessibilityHidden(true)
                    }
                    Text(surahRowSubtitle(surah))
                        .font(BayaanFont.ui(size: 12, weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary)
                }
            }

            Spacer()

            if language != .ar {
                Text(surah.nameArabic)
                    .font(BayaanFont.quranArabic(size: 18))
                    .foregroundStyle(isCurrent ? theme.readableAccent() : theme.text.opacity(0.85))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func surahRowSubtitle(_ surah: SurahMeta) -> String {
        let versesLabel = BayaanPlayerStudyL10n.tPlural(
            "home:surahItem.verses",
            count: Int(surah.versesCount),
            engine: engine,
            language: language,
            enOne: "{{count}} verse",
            enOther: "{{count}} verses",
            arOne: "آية واحدة",
            arTwo: "آيتان",
            arFew: "{{count}} آيات",
            arMany: "{{count}} آية",
            arOther: "{{count}} آية"
        )
        let revelationLabel = surah.revelationPlace == .makkah
            ? BayaanPlayerStudyL10n.t("common:revelation.Makkah", engine: engine, language: language, en: "Meccan", ar: "مكية")
            : BayaanPlayerStudyL10n.t("common:revelation.Madinah", engine: engine, language: language, en: "Medinan", ar: "مدنية")
        return language == .ar
            ? "\(revelationLabel) · \(versesLabel)"
            : "\(surah.translatedNameEnglish) · \(versesLabel)"
    }

    var body: some View {
        let allSurahs = engine.surahs()
        let shownReciter = activeReciter
        let shownStream = resolvedStream
        let surahs: [SurahMeta] = shownStream.map {
            TabletReciterPaneQueue.availableSurahs(allSurahs, in: $0)
        } ?? allSurahs
        let reciterTitle: String = activeReciter.map { M5Formatting.reciterDisplayName($0, language: language) }
            ?? player.currentTrackSummary.map { BayaanPlayerStudyL10n.localizedTrackArtist($0, engine: engine, language: language) }
            ?? BayaanPlayerStudyL10n.t("common:terms.reciter", engine: engine, language: language, en: "Reciter", ar: "القارئ")
        let switchReciterLabel = BayaanPlayerStudyL10n.t(
            "reader:playerBar.changeReciterButton",
            engine: engine,
            language: language,
            en: "Change Reciter",
            ar: "تغيير القارئ"
        )

        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reciterTitle)
                            .font(BayaanFont.ui(size: 20, weight: .bold, language: language))
                            .foregroundStyle(theme.text)
                        if let reciter = activeReciter {
                            Text(
                                BayaanPlayerStudyL10n.tPlural(
                                    "player:reciterProfile.rewayatCount",
                                    count: reciter.rewayat.count,
                                    engine: engine,
                                    language: language,
                                    enOne: "{{count}} rewayah",
                                    enOther: "{{count}} rewayat",
                                    arOne: "رواية واحدة",
                                    arTwo: "روايتان",
                                    arFew: "{{count}} روايات",
                                    arMany: "{{count}} رواية",
                                    arOther: "{{count}} رواية"
                                )
                            )
                            .font(BayaanFont.ui(size: 13, weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                        }
                    }
                    Spacer()
                    Button(switchReciterLabel) {
                        onOpenAllReciters()
                    }
                    .font(BayaanFont.ui(size: 13.5, weight: .semibold, language: language))
                    .foregroundStyle(theme.readableAccent())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(theme.readableAccent().opacity(0.12), in: Capsule())
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tablet_reciter_switch_button")
                }

                if let reciter = shownReciter, reciter.rewayat.count > 1 {
                    rewayahChips(
                        TabletReciterPaneQueue.profileStreams(of: reciter, engine: engine),
                        selectedId: shownStream?.id
                    )
                }

                LazyVStack(spacing: 6) {
                    ForEach(surahs) { surah in
                        surahRow(surah, in: surahs, reciter: shownReciter, stream: shownStream)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, bottomInset + 20)
        }
        .task(id: "\(shownReciter?.id ?? "")|\(shownStream?.id ?? "")") { refreshLovedSurahs() }
        .onChange(of: player.lovedTrackIDs) { refreshLovedSurahs() }
    }
}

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
private struct TabletLiveScrubberView: View {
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

/// Isolated trailing Quran text pane so word/verse follow-along updates (`activeVerseKey`,
/// `currentMappedAyah`, `currentWordSegment`, `isInBasmalaIntro`) invalidate ONLY the right-hand
/// Quran column without rebuilding `TabletPlayerLayout` or open native iPad `UIMenu` popovers.
private struct TabletTextPaneView: View {
    let player: BayaanAudioPlayer
    let engine: any BayaanEngineProtocol
    let showTranslation: Bool
    let showWordByWord: Bool
    let arabicFontSize: CGFloat
    let activeTranslationIds: [String]
    let tajweedEnabled: Bool
    let bottomInset: CGFloat
    @Binding var followAlongUserScrolled: Bool
    let onEditUploadDetails: (() -> Void)?
    let onOpenVerseStudy: (VerseSelectionPayload) -> Void

    private var activeVerseKeySet: Set<String> {
        if let mapped = player.currentMappedAyah, !mapped.hafsKeys.isEmpty {
            return Set(mapped.hafsKeys)
        }
        if let key = player.activeVerseKey {
            return [key.keyString]
        }
        return []
    }

    private var activeUnitKeySet: Set<String> {
        Set(player.currentMappedAyah?.unitKeys ?? [])
    }

    private var resolvedTrackRewayah: RewayahId {
        player.resolvedRewayah(for: player.currentTrackSummary).rewayah
    }

    var body: some View {
        let track = player.currentTrackSummary
        let isUntaggedUpload = (
            track?.localPath != nil
            && track?.surah == nil
            && track?.id.hasPrefix("upload-") == true
            && track?.source != .adhkar
        )
        let isAdhkarOrNonSurah = (track?.source == .adhkar) || (track != nil && track?.surah == nil && !isUntaggedUpload)

        if isUntaggedUpload, let track {
            PlayerUploadPlaceholderView(
                track: track,
                engine: engine,
                onEditDetails: onEditUploadDetails
            )
            .padding(.bottom, bottomInset)
        } else if isAdhkarOrNonSurah, let track {
            PlayerAdhkarNowPlayingView(
                track: track,
                engine: engine,
                topInset: 12,
                bottomInset: bottomInset
            )
            .frame(maxWidth: TabletPlayerMetrics.readingColumnMax)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let currentSurah = track?.surah {
            PlayerQuranView(
                surahNumber: currentSurah,
                activeAyah: player.activeVerseKey?.ayah,
                activeVerseKeys: activeVerseKeySet,
                activeUnitKeys: activeUnitKeySet,
                activeWordPosition: player.currentWordSegment?.wordPosition,
                isBasmalaActive: player.isInBasmalaIntro,
                displayedRewayah: resolvedTrackRewayah,
                followAlongLocked: player.followAlongEnabled && player.isFollowAlongAvailable && !followAlongUserScrolled,
                showTranslation: showTranslation,
                showWordByWord: showWordByWord,
                arabicFontSize: arabicFontSize,
                activeTranslationIds: activeTranslationIds,
                tajweedEnabled: tajweedEnabled,
                topInset: 12,
                bottomInset: bottomInset + BayaanScale.vs(60),
                horizontalPadding: 0,
                engine: engine,
                onTapVerse: {
                    // Tablet never toggles immersive mode (`PlayerPaneBody.tsx:14-18`)
                },
                onTapAyahPlay: { ayah in
                    player.seekToAyah(ayah)
                },
                onTapRewayahUnitPlay: { unitKey, fallbackHafsAyah in
                    player.seekToRewayahUnit(
                        unitKey,
                        rewayah: resolvedTrackRewayah,
                        fallbackHafsAyah: fallbackHafsAyah
                    )
                },
                onOpenVerseStudy: onOpenVerseStudy,
                onUserScrolledManually: {
                    followAlongUserScrolled = true
                }
            )
            .padding(.horizontal, BayaanScale.ms(20))
            .frame(maxWidth: TabletPlayerMetrics.readingColumnMax + BayaanScale.ms(40))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Color.clear
        }
    }
}
