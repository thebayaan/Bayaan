import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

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
    @State private var viewActions = BayaanViewActions()
    @Environment(\.playerUploads) private var uploadStore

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
        activeTranslationIds: [String] = [BayaanTranslationDefaults.editionId],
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

    private var shownTrack: AudioTrack? {
        FullPlayerView.shownTrack(of: player, uploads: uploadStore)
    }

    private var supportsSurahControls: Bool {
        guard let track = shownTrack else { return false }
        return track.surah != nil && track.source != .adhkar
    }

    private var hasReciter: Bool {
        supportsSurahControls && !(shownTrack?.reciterId ?? "").isEmpty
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

    private func dismiss() {
        viewActions.dismiss()
    }

    public var body: some View {
        viewBody.readsViewActions(into: viewActions)
    }

    @ViewBuilder private var viewBody: some View {
        ZStack(alignment: .bottom) {
            theme.readingSurface.background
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
        .onChange(of: [shownTrack?.reciterId, shownTrack?.rewayahId]) {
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
            .accessibilityElement(children: .contain)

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
                    .environment(\.bayaanTheme, theme.readingSurface)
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
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 16)
                        .frame(minHeight: 30)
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
        .frame(minHeight: 36)
        .background(theme.text.opacity(0.06), in: Capsule())
        // Beyond this the three names no longer fit beside the buttons of the bar.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var readingTools: some View {
        let followAvail = supportsSurahControls && isFollowAlongSupported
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
              let track = shownTrack,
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
        let track = shownTrack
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
            // Behind the button: a gesture of the bar itself gave its only button the bar's whole width
            // for VoiceOver and everything else that taps the middle of a control.
            .background {
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(dismissDrag())
            }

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
        let track = shownTrack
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

    /// The catalogue's flag as well as loaded timings (`useFollowAlong.ts`).
    private var isFollowAlongSupported: Bool {
        guard player.currentSurahMapping?.mode != .disabled else { return false }
        return player.isFollowAlongAvailable
            || FullPlayerView.hasFollowAlongTimings(track: shownTrack, engine: engine)
    }

    private func handleFollowAlongTap() {
        if !isFollowAlongSupported {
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
