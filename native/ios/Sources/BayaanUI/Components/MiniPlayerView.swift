import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

/// Production capsule mini-player matching `develop-ref/components/player/v2/MiniPlayer/index.tsx`
/// and `FloatingPlayer/index.tsx` (`VISUAL_SPEC_M2_M3_M4.json:1234-1260`):
///
/// - ZERO progress bar (`VISUAL_SPEC_M2_M3_M4.json:1234`).
/// - Exact `48pt` iOS 26 `UITabAccessory` / floating Liquid Glass capsule height (`paddingHorizontal: 14pt`,
///   `paddingVertical: 4pt`, `gap: 10pt`, `36×36pt` `borderRadius: 8` artwork cleanly inset from capsule left arc).
/// - Title `Manrope-SemiBold 13pt` at full `theme.text` (`opacity: 1.0`); subtitle `Manrope-Medium 11pt`
///   at `theme.text.opacity(0.50)` (`spacing: 2pt`) showing reciter name ONLY (never verse key).
/// - Single trailing `36×36pt` Play/Pause button (`22pt` icon on iOS 26 glass / `20pt` on floating).
/// - Separate VoiceOver hit targets for expand body vs Play/Pause; swipe up expands Full Player.
///   As in RN, a swipe down does nothing.
public struct MiniPlayerView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.playerUploads) private var uploadStore

    public let player: BayaanAudioPlayer
    public let useGlassContainer: Bool
    public let hostedInBottomAccessory: Bool
    /// Vertical translation of a swipe up that opens the player under the finger. Without it, the
    /// player opens on release.
    public let onExpandDragChanged: ((CGFloat) -> Void)?
    /// Vertical translation and velocity (pt/s) at the end of that swipe.
    public let onExpandDragEnded: ((CGFloat, CGFloat) -> Void)?
    public let onTapExpand: () -> Void

    @State private var isExpandDragActive = false
    @GestureState private var isDragging = false

    public init(
        player: BayaanAudioPlayer,
        useGlassContainer: Bool = true,
        hostedInBottomAccessory: Bool = false,
        onExpandDragChanged: ((CGFloat) -> Void)? = nil,
        onExpandDragEnded: ((CGFloat, CGFloat) -> Void)? = nil,
        onTapExpand: @escaping () -> Void
    ) {
        self.player = player
        self.useGlassContainer = useGlassContainer
        self.hostedInBottomAccessory = hostedInBottomAccessory
        self.onExpandDragChanged = onExpandDragChanged
        self.onExpandDragEnded = onExpandDragEnded
        self.onTapExpand = onTapExpand
    }

    private var localizationEngine: (any BayaanEngineProtocol)? {
        player.ambientMixer.localizationEngine
    }

    private func titleText(for track: AudioTrack) -> String {
        BayaanPlayerStudyL10n.localizedTrackTitle(track, engine: localizationEngine, language: language)
    }

    private func subtitleText(for track: AudioTrack) -> String {
        BayaanPlayerStudyL10n.localizedTrackArtist(track, engine: localizationEngine, language: language)
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: localizationEngine, language: language, en: en, ar: ar)
    }

    public var body: some View {
        #if DEBUG
        // Under test: whether iOS keeps the views in the window when the bar is never handed an empty content.
        if hostedInBottomAccessory, ProcessInfo.processInfo.arguments.contains("-BayaanMiniPlayerKeepsContent") {
            ZStack { playerOfTrack }.frame(maxWidth: .infinity, minHeight: 48, maxHeight: 48)
        } else {
            playerOfTrack
        }
        #else
        playerOfTrack
        #endif
    }

    @ViewBuilder
    private var playerOfTrack: some View {
        // Adhkar and Mushaf audio only pause the Quran player, which stays here to be resumed.
        if let track = player.mainPlayerTrack.map({ uploadStore?.shownTrack($0) ?? $0 }) {
            let isMainActive = player.isMainPlayerActive
            let isLoading = isMainActive && player.currentPlaybackStatus == .loading
            let showSpinner = isMainActive && player.showBufferingSpinner
            let isPlaying = isMainActive && (player.isActivelyPlaying || isLoading)
            let subtitle = subtitleText(for: track)

            swiftUIMiniPlayerBody(
                track: track,
                subtitle: subtitle,
                isLoading: isLoading,
                showSpinner: showSpinner,
                isPlaying: isPlaying
            )
        }
    }

    private func swiftUIMiniPlayerBody(
        track: AudioTrack,
        subtitle: String,
        isLoading: Bool,
        showSpinner: Bool,
        isPlaying: Bool
    ) -> some View {
        let displayTitle = titleText(for: track)
        let nowPlayingLabel = BayaanPlayerStudyL10n.tWith(
            "player:a11y.nowPlaying",
            params: [
                TranslationParam(key: "title", value: displayTitle),
                TranslationParam(key: "artist", value: subtitle),
            ],
            engine: localizationEngine,
            language: language,
            en: "{{title}}, {{artist}}",
            ar: "{{title}}، {{artist}}"
        )
        let openPlayerHint = tr("player:a11y.openPlayer", en: "Opens the full player", ar: "يفتح المشغّل الكامل")
        let playPauseLabel = isPlaying
            ? tr("common:actions.pause", en: "Pause", ar: "إيقاف مؤقت")
            : tr("common:actions.play", en: "Play", ar: "تشغيل")
        let playbackStatusValue = showSpinner
            ? tr("common:status.loading", en: "Loading…", ar: "جارٍ التحميل…")
            : (isPlaying
                ? tr("home:surahItem.a11yPlaying", en: "currently playing", ar: "قيد التشغيل")
                : "")

        return HStack(spacing: 10) {
                // Separate VoiceOver hit target for expanding full player (`MiniPlayer/index.tsx:76-89`)
                Button {
                    guard buttonMayAct() else { return }
                    onTapExpand()
                } label: {
                    HStack(spacing: 10) {
                        reciterAvatar(for: track)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(displayTitle)
                                .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                                .foregroundStyle(theme.text)
                                .lineLimit(1)

                            Text(subtitle)
                                .font(BayaanFont.ui(size: 11, weight: .medium, language: language))
                                .foregroundStyle(theme.text.opacity(0.5))
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)
                    }
                    .background(Color.black.opacity(0.001))
                    .contentShape(Rectangle())
                }
                .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.985))
                .accessibilityLabel(nowPlayingLabel)
                .accessibilityHint(openPlayerHint)
                .accessibilityIdentifier("mini_player_expand_button")

                // Single Play/Pause button (`MiniPlayer/index.tsx:112-129`)
                Button {
                    guard buttonMayAct() else { return }
                    togglePlayback()
                } label: {
                    Group {
                        if showSpinner {
                            ProgressView()
                                .controlSize(.small)
                                .tint(theme.text)
                        } else {
                            BayaanIconView(
                                isPlaying ? .pause : .play,
                                size: useGlassContainer ? 22 : 20,
                                color: theme.text
                            )
                        }
                    }
                    .frame(width: 36, height: 36)
                    .background(Color.black.opacity(0.001))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isLoading)
                .accessibilityLabel(playPauseLabel)
                .accessibilityValue(playbackStatusValue)
                .accessibilityIdentifier("mini_player_play_pause_button")
                .environment(\.layoutDirection, .leftToRight)
            }
            .padding(.horizontal, 14)
            // The system gives its accessory a fixed height; elsewhere the pill grows with the text, as in RN.
            .padding(.vertical, hostedInBottomAccessory ? 4 : 7)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 48, maxHeight: hostedInBottomAccessory ? 48 : nil)
            .background { tapRescue }
            .modifier(
                CapsuleSurfaceModifier(
                    enabled: !hostedInBottomAccessory,
                    useGlass: useGlassContainer,
                    theme: theme
                )
            )
            // High priority so that a swipe cancels the button it started on.
            .highPriorityGesture(swipeGesture)
            .onChange(of: isDragging) { _, dragging in
                // A gesture the system cancels never reaches `onEnded`.
                if !dragging { cancelExpandDrag() }
            }
            // Nor does one whose mini player goes away, which would leave the player half open.
            .onDisappear { cancelExpandDrag() }
            .accessibilityElement(children: .contain)
    }

    private func buttonMayAct() -> Bool {
        #if os(iOS)
        return MiniPlayerTapRescue.buttonMayAct()
        #else
        return true
        #endif
    }

    private func togglePlayback() { playbackToggle()() }

    /// Pause or Play, as the button shows it now.
    private func playbackToggle() -> () -> Void {
        let isMainActive = player.isMainPlayerActive
        if isMainActive, player.currentPlaybackStatus == .loading { return {} }
        if isMainActive, player.isActivelyPlaying { return { player.dispatch(.pause) } }
        return { player.playMainPlayer() }
    }

    @ViewBuilder
    private var tapRescue: some View {
        #if os(iOS)
        if hostedInBottomAccessory, Self.rescuesTaps {
            MiniPlayerTapRescue { fromLeading, width in
                Self.isOnPlayButton(fromLeading: fromLeading, width: width) ? playbackToggle() : onTapExpand
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        #endif
    }

    #if DEBUG
    /// The walk that counts lost taps also starts the app without the rescue.
    private static let rescuesTaps = !ProcessInfo.processInfo.arguments.contains("-BayaanMiniPlayerWithoutRescue")
    #else
    private static let rescuesTaps = true
    #endif

    /// Play is 36 points wide with 14 beside it; half of the gap to its neighbour belongs to it.
    nonisolated static func isOnPlayButton(fromLeading: CGFloat, width: CGFloat) -> Bool {
        fromLeading >= width - 14 - 36 - 5
    }

    private func cancelExpandDrag() {
        guard isExpandDragActive else { return }
        isExpandDragActive = false
        onExpandDragEnded?(0, 0)
    }

    /// From here on a finger on the mini player swipes and no longer taps.
    static let swipeDistance: CGFloat = 16

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: Self.swipeDistance)
            .updating($isDragging) { _, state, _ in
                state = true
            }
            .onChanged { value in
                guard let onExpandDragChanged else { return }
                let translation = value.translation
                if !isExpandDragActive {
                    guard translation.height < 0, abs(translation.height) > abs(translation.width) else { return }
                    isExpandDragActive = true
                }
                onExpandDragChanged(translation.height)
            }
            .onEnded { value in
                let translationY = value.translation.height
                if isExpandDragActive {
                    isExpandDragActive = false
                    onExpandDragEnded?(translationY, value.velocity.height)
                } else if translationY < -20 {
                    onTapExpand()
                }
            }
    }

    @ViewBuilder
    private func reciterAvatar(for track: AudioTrack) -> some View {
        let size: CGFloat = 36
        let palette = SurahMeshPalettes.palette(forSurah: Int(track.surah ?? 1))

        BayaanAsyncReciterPortraitView(
            artistName: track.artist,
            artworkUrl: track.artworkUrl,
            maxPixelSize: 120
        ) {
            monogramAvatar(track: track, palette: palette)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func monogramAvatar(track: AudioTrack, palette: BayaanMeshPalette) -> some View {
        let initials = track.artist
            .split(separator: " ")
            .prefix(2)
            .compactMap(\.first)
            .map(String.init)
            .joined()
        return ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.text.opacity(0.06))
                .overlay {
                    SurahGradientMesh(palette: palette, isDark: theme.isDarkMode, intensity: 1.8)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            Text(initials.isEmpty ? (language == .ar ? "ب" : "B") : initials)
                .font(BayaanFont.ui(size: 12, weight: .bold, language: language))
                .foregroundStyle(theme.text.opacity(0.8))
        }
    }
}

// MARK: - iPad Sidebar Docked Player (`TabletDockedPlayer.tsx` 1:1)

/// Production iPad sidebar docked player matching `develop-ref/components/tablet/TabletDockedPlayer.tsx:106-237`
/// (`VISUAL_SPEC_M2_M3_M4.json:1262-1280`):
/// - Surface: `Color(text).alpha(0.04)`, `hairlineWidth` border `Color(text).alpha(0.08)`, `borderRadius: 14`.
/// - ZERO progress bar, ZERO Next button.
/// - Compact rail mode (`width: 56`, `padding: 6`, `gap: 6`, `40×40` rounded-8 artwork, single `28×28` Play/Pause `16pt`).
/// - Expanded sidebar mode (`padding: 8`, `gap: 10`, `40×40` rounded-8 artwork on LEFT,
///   `13pt Manrope-SemiBold` title @ `0.95` + `11pt Manrope-Medium` reciter-only subtitle @ `0.55`,
///   single `32×32` Play/Pause `20pt` @ full `theme.text` opacity on RIGHT).
public struct BayaanTabletDockedPlayer: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.playerUploads) private var uploadStore

    public let player: BayaanAudioPlayer
    public let compact: Bool
    public let onDismiss: (() -> Void)?
    public let onExpand: () -> Void

    public init(
        player: BayaanAudioPlayer,
        compact: Bool,
        onDismiss: (() -> Void)? = nil,
        onExpand: @escaping () -> Void
    ) {
        self.player = player
        self.compact = compact
        self.onDismiss = onDismiss
        self.onExpand = onExpand
    }

    private var localizationEngine: (any BayaanEngineProtocol)? {
        player.ambientMixer.localizationEngine
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: localizationEngine, language: language, en: en, ar: ar)
    }

    private func togglePlayback(isPlaying: Bool) {
        if isPlaying {
            player.dispatch(.pause)
        } else {
            player.playMainPlayer()
        }
    }

    public var body: some View {
        // Adhkar and Mushaf audio only pause the Quran player, which stays here to be resumed.
        if let track = player.mainPlayerTrack.map({ uploadStore?.shownTrack($0) ?? $0 }) {
            let isMainActive = player.isMainPlayerActive
            let isLoading = isMainActive && player.currentPlaybackStatus == .loading
            let showSpinner = isMainActive && player.showBufferingSpinner
            let isPlaying = isMainActive && (player.isActivelyPlaying || isLoading)
            let displayTitle = BayaanPlayerStudyL10n.localizedTrackTitle(track, engine: localizationEngine, language: language)
            let artistName = BayaanPlayerStudyL10n.localizedTrackArtist(track, engine: localizationEngine, language: language)
            let nowPlayingLabel = BayaanPlayerStudyL10n.tWith(
                "player:a11y.nowPlaying",
                params: [
                    TranslationParam(key: "title", value: displayTitle),
                    TranslationParam(key: "artist", value: artistName),
                ],
                engine: localizationEngine,
                language: language,
                en: "{{title}}, {{artist}}",
                ar: "{{title}}، {{artist}}"
            )
            let openPlayerHint = tr("player:a11y.openPlayer", en: "Opens the full player", ar: "يفتح المشغّل الكامل")
            // While loading nothing sounds yet, so the button is Play and busy (`usePlayerA11y.ts`).
            let playPauseLabel = isMainActive && !isLoading && player.isActivelyPlaying
                ? tr("common:actions.pause", en: "Pause", ar: "إيقاف مؤقت")
                : tr("common:actions.play", en: "Play", ar: "تشغيل")
            let playbackStatusValue = showSpinner
                ? tr("common:status.loading", en: "Loading…", ar: "جارٍ التحميل…")
                : ""
            let busyTraits: AccessibilityTraits = showSpinner ? .updatesFrequently : []
            let togglePlaybackLabel = tr("common:keyboard.playPause", en: "Play/Pause", ar: "تشغيل/إيقاف مؤقت")

            Group {
                if compact {
                    VStack(spacing: 6) {
                        Button(action: onExpand) {
                            dockedArtwork(for: track)
                        }
                        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.96))
                        .accessibilityLabel(nowPlayingLabel)
                        .accessibilityHint(openPlayerHint)
                        .accessibilityIdentifier("tablet_docked_expand_button")

                        Button {
                            guard !isLoading else { return }
                            togglePlayback(isPlaying: isPlaying)
                        } label: {
                            Group {
                                if showSpinner {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .tint(theme.text)
                                } else {
                                    BayaanIconView(
                                        isPlaying ? .pause : .play,
                                        size: 16,
                                        color: theme.text
                                    )
                                }
                            }
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isLoading)
                        .accessibilityLabel(playPauseLabel)
                        .accessibilityValue(playbackStatusValue)
                        .accessibilityAddTraits(busyTraits)
                        .accessibilityIdentifier("tablet_docked_play_pause_button")
                        .environment(\.layoutDirection, .leftToRight)
                    }
                    // CSS border-box parity: Yoga `padding: 6` + `borderWidth: 0.5` inset (`[M9-2V-R2-02]`).
                    .padding(6.5)
                    .frame(width: 56)
                } else {
                    HStack(spacing: 10) {
                        Button(action: onExpand) {
                            HStack(spacing: 10) {
                                dockedArtwork(for: track)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(displayTitle)
                                        .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                                        .foregroundStyle(theme.text.opacity(0.95))
                                        .lineLimit(1)

                                    Text(artistName)
                                        .font(BayaanFont.ui(size: 11, weight: .medium, language: language))
                                        .foregroundStyle(theme.textSecondary.opacity(0.85))
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.985))
                        .accessibilityLabel(nowPlayingLabel)
                        .accessibilityHint(openPlayerHint)
                        .accessibilityIdentifier("tablet_docked_expand_button")

                        Button {
                            guard !isLoading else { return }
                            togglePlayback(isPlaying: isPlaying)
                        } label: {
                            Group {
                                if showSpinner {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(theme.text)
                                } else {
                                    BayaanIconView(
                                        isPlaying ? .pause : .play,
                                        size: 20,
                                        color: theme.text
                                    )
                                }
                            }
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isLoading)
                        .accessibilityLabel(playPauseLabel)
                        .accessibilityValue(playbackStatusValue)
                        .accessibilityAddTraits(busyTraits)
                        .accessibilityIdentifier("tablet_docked_play_pause_button")
                        .environment(\.layoutDirection, .leftToRight)
                    }
                    // CSS border-box parity: Yoga `padding: 8` + `borderWidth: 0.5` inset (`[M9-2V-R2-02]`).
                    .padding(8.5)
                }
            }
            .background(
                theme.text.opacity(0.04),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(theme.text.opacity(0.08), lineWidth: 0.5)
                    .allowsHitTesting(false)
            )
            .bayaanPointerHover(cornerRadius: 14)
            .accessibilityAction(named: Text(togglePlaybackLabel)) {
                guard !isLoading else { return }
                togglePlayback(isPlaying: isPlaying)
            }
        }
    }

    @ViewBuilder
    private func dockedArtwork(for track: AudioTrack) -> some View {
        let palette = SurahMeshPalettes.palette(forSurah: Int(track.surah ?? 1))
        BayaanAsyncReciterPortraitView(
            artistName: track.artist,
            artworkUrl: track.artworkUrl,
            maxPixelSize: 128
        ) {
            SurahGradientMesh(palette: palette, isDark: theme.isDarkMode, intensity: 1.6)
                .overlay {
                    BayaanIconView(.quran, size: 16, color: theme.text.opacity(0.8))
                }
        }
        .frame(width: 40, height: 40)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - Async Reciter Portrait Loader

/// Decodes bundled reciter portraits off the main thread via `cachedReciterPortrait` +
/// `loadReciterPortraitAsync`, preventing synchronous disk/image decode hitches in SwiftUI `body`.
internal struct BayaanAsyncReciterPortraitView<Fallback: View>: View {
    let artistName: String
    let artworkUrl: String?
    let maxPixelSize: Int
    @ViewBuilder let fallback: () -> Fallback

    @State private var decodedImage: BayaanPlatformImage?
    @State private var decodedKey: String

    init(
        artistName: String,
        artworkUrl: String?,
        maxPixelSize: Int,
        @ViewBuilder fallback: @escaping () -> Fallback
    ) {
        self.artistName = artistName
        self.artworkUrl = artworkUrl
        self.maxPixelSize = maxPixelSize
        self.fallback = fallback
        let key = "\(artistName)|\(maxPixelSize)"
        let cached = BayaanAssetResolver.shared.cachedReciterPortrait(
            name: artistName,
            maxPixelSize: maxPixelSize
        )
        self._decodedImage = State(initialValue: cached)
        self._decodedKey = State(initialValue: cached != nil ? key : "")
    }

    var body: some View {
        let lookupKey = "\(artistName)|\(maxPixelSize)"
        let resolvedImage: BayaanPlatformImage? =
            (decodedKey == lookupKey ? decodedImage : nil)
            ?? BayaanAssetResolver.shared.cachedReciterPortrait(
                name: artistName,
                maxPixelSize: maxPixelSize
            )

        ZStack {
            // The catalogue photo comes first, as in RN's `ReciterImage`.
            if let urlStr = artworkUrl, let url = URL(string: urlStr) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        bundledPortrait(resolvedImage)
                    }
                }
            } else {
                bundledPortrait(resolvedImage)
            }
        }
        .task(id: lookupKey) {
            if let cached = BayaanAssetResolver.shared.cachedReciterPortrait(
                name: artistName,
                maxPixelSize: maxPixelSize
            ) {
                decodedImage = cached
                decodedKey = lookupKey
                return
            }
            let loaded = await BayaanAssetResolver.shared.loadReciterPortraitAsync(
                name: artistName,
                maxPixelSize: maxPixelSize
            )
            if !Task.isCancelled {
                decodedImage = loaded
                decodedKey = lookupKey
            }
        }
    }

    @ViewBuilder
    private func bundledPortrait(_ localImage: BayaanPlatformImage?) -> some View {
        if let localImage {
            #if os(iOS)
            Image(uiImage: localImage)
                .resizable()
                .scaledToFill()
            #elseif os(macOS)
            Image(nsImage: localImage)
                .resizable()
                .scaledToFill()
            #endif
        } else {
            fallback()
        }
    }
}

// MARK: - Capsule Surface Modifier

private struct CapsuleSurfaceModifier: ViewModifier {
    let enabled: Bool
    let useGlass: Bool
    let theme: BayaanTheme

    func body(content: Content) -> some View {
        if !enabled {
            content
        } else if useGlass {
            #if os(iOS) && compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content
                    .bayaanGlassSurface(
                        in: Capsule(style: .continuous),
                        interactive: false,
                        showBorder: false
                    )
            } else {
                fallbackCapsule(content)
            }
            #else
            fallbackCapsule(content)
            #endif
        } else {
            fallbackCapsule(content)
        }
    }

    private func fallbackCapsule(_ content: Content) -> some View {
        content.frostedCapsule(theme: theme)
    }
}
