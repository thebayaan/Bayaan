import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

extension FullPlayerView {
    // MARK: - Phone Full Player Body (`PlayerContent/index.tsx` 1:1)

    func phonePlayerBody(containerWidth: CGFloat, topSafeInset: CGFloat) -> some View {
        let isUntagged = isUntaggedUpload
        let isNonSurah = isAdhkarOrNonSurahTrack
        let usesExplicitSafeTop = safeAreaTopInset != nil
        let effectiveTopInset = usesExplicitSafeTop ? topSafeInset : 0
        // Exact `PlayerContent/index.tsx:243`: `insets.top + @ms(4) + headerHeight`
        let contentTopPadding: CGFloat = topSafeInset + BayaanScale.ms(4) + BayaanScale.ms(61.0)
        // Exact `QuranView/index.tsx:649`: `controlsHeight (~295pt) + verticalScale(60)`
        let contentBottomPadding: CGFloat = 296 + BayaanScale.vs(60)
        let cardMarginH: CGFloat = BayaanScale.ms(16)
        // Also while paused: the verse stays highlighted (`QuranView/index.tsx:595`).
        let isFollowAlongLocked = supportsSurahControls
            && player.followAlongEnabled
            && player.isFollowAlongAvailable
            && !followAlongUserScrolled
            && verseTimesFit

        let isDismissDragEnabled = activeSheet == nil
        // Use `.global` coordinate space so translating the player container during interactive
        // swipe-down does not shift the drag origin and stall dismissal (`RF-01`).
        let dismissDrag = DragGesture(minimumDistance: 16, coordinateSpace: .global)
            .onChanged { value in
                guard isDismissDragEnabled else { return }
                guard abs(value.translation.height) > abs(value.translation.width) else { return }
                onInteractiveDragChanged?(value.translation.height)
            }
            .onEnded { value in
                guard isDismissDragEnabled else { return }
                onInteractiveDragEnded?(value.translation.height, value.velocity.height)
            }
        let pullDownAction: PlayerPullDownAction? = onInteractiveDragChanged == nil ? nil : PlayerPullDownAction(
            onChanged: { translationY in
                if isDismissDragEnabled { onInteractiveDragChanged?(translationY) }
            },
            onEnded: { translationY, velocityY in
                onInteractiveDragEnded?(translationY, velocityY)
            }
        )
        // These screens have no text to tap, so nothing would bring the controls back.
        let cannotLeaveImmersive = isUntagged || currentTrack == nil

        // The verses and the queue follow the reading theme; the header and controls stay on the chrome.
        let surface = theme.readingSurface
        let surfaceColor = surface.background

        return ZStack {
            surfaceColor
                .ignoresSafeArea()

            // Edge-to-edge QuranView, AdhkarNowPlaying, UploadPlaceholder, or inline QueueList (`PlayerContent/index.tsx:204-249`)
            if showQueueInline {
                PlayerQueueListView(
                    player: player,
                    topInset: contentTopPadding,
                    bottomInset: contentBottomPadding,
                    onGoToReciter: onGoToReciter.map { cb in
                        { rid in
                            closePlayer()
                            cb(rid)
                        }
                    }
                )
                .environment(\.bayaanTheme, surface)
                .ignoresSafeArea()
            } else if isUntagged, let track = currentTrack {
                PlayerUploadPlaceholderView(
                    track: track,
                    engine: engine,
                    onEditDetails: playerOptionsPayload.onEditDetails
                )
            } else if isNonSurah, let track = currentTrack {
                PlayerAdhkarNowPlayingView(
                    track: track,
                    engine: engine,
                    topInset: contentTopPadding,
                    bottomInset: contentBottomPadding,
                    onTapBackground: {
                        withAnimation(.easeInOut(duration: 0.30)) {
                            isImmersive.toggle()
                        }
                    }
                )
            } else if let surahNum = currentTrack?.surah, currentTrack?.source != .adhkar {
                PlayerQuranView(
                    surahNumber: surahNum,
                    activeAyah: verseTimesFit ? player.activeVerseKey?.ayah : nil,
                    activeVerseKeys: activeVerseKeySet,
                    activeUnitKeys: activeUnitKeySet,
                    activeWordPosition: nil,
                    isBasmalaActive: player.isInBasmalaIntro && verseTimesFit,
                    displayedRewayah: resolvedTrackRewayah.rewayah,
                    followAlongLocked: isFollowAlongLocked,
                    showTranslation: showTranslation,
                    showWordByWord: showWordByWord,
                    arabicFontSize: arabicFontSize,
                    activeTranslationIds: activeTranslationIdsForDisplay,
                    tajweedEnabled: cachedTajweedEnabled,
                    topInset: contentTopPadding,
                    bottomInset: contentBottomPadding,
                    engine: engine,
                    onTapVerse: {
                        withAnimation(.easeInOut(duration: 0.30)) {
                            isImmersive.toggle()
                        }
                    },
                    onTapAyahPlay: { ayah in
                        guard verseTimesFit else { return Self.postOtherSurahNotice(player) }
                        player.seekToAyah(ayah)
                    },
                    onTapRewayahUnitPlay: { unitKey, fallbackHafsAyah in
                        guard verseTimesFit else { return Self.postOtherSurahNotice(player) }
                        player.seekToRewayahUnit(
                            unitKey,
                            rewayah: resolvedTrackRewayah.rewayah,
                            fallbackHafsAyah: fallbackHafsAyah
                        )
                    },
                    onOpenVerseStudy: { payload in
                        presentVerseStudy(payload)
                    },
                    onUserScrolledManually: followAlongScrollAction,
                    onRecenter: followAlongRecenterAction
                )
                .environment(\.bayaanTheme, surface)
                .ignoresSafeArea()
            } else {
                Color.clear
                    .ignoresSafeArea()
            }

            // Top status-bar & floating-header backdrop mask: the solid surface colour through
            // the full `topSafeInset` so scrolled Arabic/English verses NEVER bleed behind the
            // iOS status bar (`9:41`, signal, battery), then fading softly down behind the
            // floating glass header capsule.
            VStack(spacing: 0) {
                surfaceColor
                    .frame(height: max(0, topSafeInset))
                LinearGradient(
                    stops: [
                        .init(color: surfaceColor, location: 0.0),
                        .init(color: surfaceColor.opacity(0.92), location: 0.35),
                        .init(color: surfaceColor.opacity(0.45), location: 0.72),
                        .init(color: surfaceColor.opacity(0.0), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: BayaanScale.ms(44))
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)

            // Floating Top Header + Floating Bottom Controls (300ms Immersive fade)
            // Positioned identically to `PlayerContent/index.tsx:258, 361`:
            // header at `insets.top + @ms(4)`, bottom controls at absolute `bottom: @ms(20)`.
            // Constrained strictly to `containerWidth` so Header & Controls align symmetrically (`L=R=@ms(16)`).
            VStack(spacing: 8) {
                headerOverlay(
                    dismissDrag: dismissDrag,
                    isDismissDragEnabled: isDismissDragEnabled
                )
                    .padding(.top, effectiveTopInset + BayaanScale.ms(4))
                    .padding(.horizontal, cardMarginH)

                Spacer()

                controlsOverlay(containerWidth: containerWidth)
                    .padding(.horizontal, cardMarginH)
                    .padding(.bottom, BayaanScale.ms(20))
                    .simultaneousGesture(dismissDrag, including: isDismissDragEnabled ? .all : .subviews)
            }
            .frame(width: containerWidth)
            .ignoresSafeArea(edges: usesExplicitSafeTop ? [.top, .bottom] : [.bottom])
            .opacity(isImmersive ? 0 : 1)
            .allowsHitTesting(!isImmersive && !(isPhoneIdiom && activeSheet != nil))
            .animation(.easeInOut(duration: 0.30), value: isImmersive)

            // Notices stay visible in immersive mode, in the place under the header.
            VStack(spacing: 0) {
                PlayerNoticesOverlayHost(player: player, engine: engine)
                    .padding(.top, effectiveTopInset + BayaanScale.ms(4) + BayaanScale.ms(61) + 8)
                    .padding(.horizontal, cardMarginH)
                Spacer(minLength: 0)
            }
            .frame(width: containerWidth)
            .ignoresSafeArea(edges: usesExplicitSafeTop ? [.top, .bottom] : [.bottom])
        }
        .environment(\.playerPullDownAction, pullDownAction)
        .onChange(of: cannotLeaveImmersive) { _, cannotLeave in
            if cannotLeave { isImmersive = false }
        }
        // A closed player is kept, and opens with its controls again (`PlayerSurface/index.tsx`).
        .onChange(of: isParked) { _, parked in
            if parked { isImmersive = false }
        }
        #if os(iOS)
        .statusBarHidden(isImmersive && !isParked)
        #endif
    }

    // MARK: - Top Floating @ms(38) Liquid Glass Header (`Header.tsx` 1:1)

    private func headerOverlay<Drag: Gesture>(
        dismissDrag: Drag,
        isDismissDragEnabled: Bool
    ) -> some View {
        let surahMeta = currentSurahMeta
        let nonSurahTitle = currentTrack.map {
            BayaanPlayerStudyL10n.localizedTrackTitle($0, engine: engine, language: language)
        } ?? BayaanPlayerStudyL10n.appName(language: language)
        let surahFallback = surahMeta?.nameArabic ?? nonSurahTitle
        let pillSize = BayaanScale.ms(44)
        let closeIconSize = BayaanScale.ms(16.5)
        let optionsIconSize = BayaanScale.ms(16.0)
        let edgeInset = BayaanScale.ms(10)
        let qcfFontSize = BayaanScale.ms(20)
        let headerRadius = BayaanScale.ms(38)

        return HStack(spacing: 0) {
            GlassPillButton(size: pillSize, showBorder: false) {
                closePlayer()
            } content: {
                Image(systemName: Self.usesGlass ? "xmark" : "chevron.down")
                    .font(.system(size: closeIconSize, weight: Self.usesGlass ? .medium : .light))
                    .foregroundStyle(theme.text)
            }
            .frame(width: pillSize, height: pillSize)
            .accessibilityLabel(tr("player:a11y.closePlayer", en: "Close player", ar: "إغلاق المشغّل"))
            .accessibilityIdentifier("player_close_button")

            // Bind `dismissDrag` ONLY to the center non-button Surah title area so `player_close_button`
            // and `player_options_button` have ZERO drag-gesture interference after animated morph expand.
            HStack(spacing: 0) {
                Spacer(minLength: 4)

                Group {
                    if let surahNum = currentTrack?.surah, currentTrack?.source != .adhkar {
                        PlayerSurahNameQCFView(
                            surahNumber: surahNum,
                            fontSize: qcfFontSize,
                            color: theme.text,
                            fallbackText: surahFallback
                        )
                        .offset(y: BayaanScale.ms(2.5))
                        .accessibilityLabel(
                            surahMeta.map { M5Formatting.surahDisplayName($0, language: language) } ?? surahFallback
                        )
                        .accessibilityIdentifier("player_surah_name")
                    } else {
                        Text(nonSurahTitle)
                            .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: BayaanScale.ms(200))

                Spacer(minLength: 4)
            }
            .frame(maxWidth: .infinity, minHeight: pillSize)
            .contentShape(Rectangle())
            .gesture(dismissDrag, including: isDismissDragEnabled ? .all : .subviews)

            Button {
                presentPlayerSheet(.options)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: optionsIconSize, weight: .medium))
                    .foregroundStyle(theme.text)
                    .frame(width: pillSize, height: pillSize)
                    .background(theme.text.opacity(0.001), in: Circle())
                    .bayaanGlassSurface(
                        in: Capsule(style: .continuous),
                        interactive: true,
                        showBorder: false
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.94))
            .disabled(currentTrack?.source == .adhkar)
            .accessibilityLabel(tr("player:a11y.moreOptions", en: "More options", ar: "خيارات إضافية"))
            .accessibilityIdentifier("player_options_button")
        }
        .padding(.horizontal, edgeInset)
        .frame(minHeight: BayaanScale.ms(54))
        .padding(.vertical, BayaanScale.ms(3.5))
        .background(
            Color.black.opacity(0.001),
            in: RoundedRectangle(cornerRadius: headerRadius, style: .continuous)
        )
        .contentShape(RoundedRectangle(cornerRadius: headerRadius, style: .continuous))
        .bayaanGlassSurface(
            in: RoundedRectangle(cornerRadius: headerRadius, style: .continuous),
            interactive: false,
            showBorder: true
        )
        // Prevent iOS 26 `.glassEffect` on the outer header capsule from coalescing
        // `player_close_button`'s accessibility frame to the full header width (`RF-01`).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player_header_bar")
    }

    /// Without Liquid Glass, RN closes the player with a thin chevron (`Header.tsx`).
    private static var usesGlass: Bool {
        #if os(iOS)
        if #available(iOS 26.0, *) { return true }
        return false
        #else
        return true
        #endif
    }

    // MARK: - Bottom Floating @ms(38) Liquid Glass Controls Card (`TrackInfo` + `ProgressBar` + `Controls` + 7 `ControlButtons`)

    private func controlsOverlay(containerWidth: CGFloat) -> some View {
        let track = currentTrack
        let isLoved = track.map { player.isTrackLoved($0.id) } ?? false
        let resolvedRewayah = resolvedTrackRewayah
        let canSwitchReciter = supportsSurahControls
        let displayTitle: String = track.map {
            BayaanPlayerStudyL10n.localizedTrackTitle($0, engine: engine, language: language)
        } ?? tr("common:status.empty", en: "Nothing here yet", ar: "لا يوجد شيء هنا بعد")
        let displayArtist: String = track.map {
            BayaanPlayerStudyL10n.localizedTrackArtist($0, engine: engine, language: language)
        } ?? tr("sheets:selectReciter.title", en: "Select Reciter", ar: "اختيار القارئ")
        let rewayahLine: String = {
            guard let track else { return "" }
            if track.source == .adhkar {
                if !track.subtitle.isEmpty && track.subtitle != track.title && track.subtitle != track.artist {
                    return track.subtitle
                }
                return tr("common:terms.adhkar", en: "Adhkar", ar: "الأذكار")
            }
            guard PlayerTrackMetadataHelper.namesRewayah(resolvedRewayah) else { return "" }
            return PlayerTrackMetadataHelper.phoneRewayahLine(
                shortLabel: resolvedRewayah.shortLabel,
                track: track,
                engine: engine,
                rewayah: resolvedRewayah.rewayah,
                language: language
            )
        }()
        let nowPlayingLabel = BayaanPlayerStudyL10n.tWith(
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
        let opensReciter = canSwitchReciter && onGoToReciter != nil && openableReciterId != nil
        let openReciterHint = opensReciter
            ? tr("player:a11y.openReciter", en: "Opens the reciter's profile", ar: "يفتح صفحة القارئ")
            : ""
        let isLoading = player.currentPlaybackStatus == .loading
        let showSpinner = player.showBufferingSpinner
        let canNext = player.capabilities.canNext && !isLoading
        let isPlaying = player.isActivelyPlaying || isLoading
        let avatarSize = BayaanScale.ms(50)
        let cardRadius = BayaanScale.ms(38)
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

        return VStack(spacing: 0) {
            // 1. TrackInfo (`TrackInfo.tsx`: @ms(50) avatar, @ms(14) bold surah, @ms(12) semibold artist, @ms(10) "Hafs • Murattal", @ms(50) love pill)
            // Exact `TrackInfo.tsx:83-107`: tapping the reciter image / track info navigates to the Reciter Profile page.
            HStack(spacing: BayaanScale.ms(8)) {
                Button {
                    guard let rid = openableReciterId, let goToReciter = onGoToReciter else { return }
                    #if os(iOS)
                    BayaanHaptics.impact(.light)
                    #endif
                    closePlayer()
                    goToReciter(rid)
                } label: {
                    HStack(spacing: BayaanScale.ms(12)) {
                        PlayerReciterArtwork(track: track, size: avatarSize, cornerRadius: avatarSize / 2)

                        VStack(alignment: .leading, spacing: BayaanScale.ms(1)) {
                            Text(displayTitle)
                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .bold, language: language))
                                .foregroundStyle(theme.text)
                                .lineLimit(1)

                            Text(displayArtist)
                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                                .foregroundStyle(theme.text.opacity(0.70))
                                .lineLimit(1)

                            if !rewayahLine.isEmpty {
                                Text(rewayahLine)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .medium, language: language))
                                    .foregroundStyle(theme.textSecondary.opacity(0.70))
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canSwitchReciter)
                .accessibilityLabel(nowPlayingLabel)
                .accessibilityHint(openReciterHint)
                .accessibilityIdentifier("player_reciter_switcher_button")

                GlassPillButton(size: avatarSize, showBorder: false) {
                    player.toggleLoveCurrentTrack()
                } content: {
                    Image(systemName: isLoved ? "heart.fill" : "heart")
                        .font(.system(size: BayaanScale.ms(18.0), weight: .medium))
                        .foregroundStyle(isLoved ? Color.red : theme.text)
                }
                .accessibilityLabel(
                    isLoved
                        ? tr("sheets:options.removeFromLoved", en: "Remove from Loved", ar: "إزالة من المحبّبة")
                        : tr("sheets:options.addToLoved", en: "Add to Loved", ar: "إضافة إلى المحبّبة")
                )
                .accessibilityIdentifier("player_love_button")
            }
            .padding(.bottom, BayaanScale.ms(10))

            // 2. Scrubber + Elapsed / Remaining Timestamps (`ProgressBar.tsx` + `PlaybackControls/index.tsx:26` @ms(16) gap)
            PhoneLiveScrubberView(player: player)
                .padding(.horizontal, BayaanScale.ms(10))
                .padding(.bottom, BayaanScale.ms(16))

            // 3. 5-Button Transport Controls (`Controls.tsx:100-218`: outer ±15s + tightly packed `centerControls` [Prev] [Play @ms(32)] [Next] — FORCED LTR)
            HStack(spacing: 0) {
                Button {
                    player.skipBackward15()
                } label: {
                    PlayerSeekBadgeGlyph(
                        forward: false,
                        color: isLoading ? theme.textSecondary.opacity(0.45) : theme.text,
                        language: language,
                        isTablet: false
                    )
                    .frame(minWidth: BayaanScale.ms(28), minHeight: BayaanScale.ms(44))
                    .background(theme.text.opacity(0.001))
                    .contentShape(Rectangle())
                }
                .buttonStyle(BayaanPressScaleStyle())
                .disabled(isLoading)
                .accessibilityLabel(skipBackLabel)
                .accessibilityIdentifier("player_seek_back_15")

                HStack(spacing: 0) {
                    Button {
                        player.dispatch(.skipPrevious)
                    } label: {
                        BayaanIconView(
                            .previous,
                            size: BayaanScale.ms(16),
                            color: isLoading ? theme.textSecondary : theme.text
                        )
                        .opacity(isLoading ? 0.5 : 1.0)
                        .padding(BayaanScale.ms(8))
                        .background(theme.text.opacity(0.001))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(BayaanPressScaleStyle())
                    .disabled(isLoading)
                    .accessibilityLabel(tr("player:a11y.previous", en: "Previous", ar: "السابق"))
                    .accessibilityIdentifier("player_prev_button")

                    Button {
                        guard !isLoading else { return }
                        player.dispatch(isPlaying ? .pause : .play)
                    } label: {
                        Group {
                            if showSpinner {
                                ProgressView()
                                    .tint(theme.text)
                                    .frame(width: BayaanScale.ms(32), height: BayaanScale.ms(32))
                            } else {
                                BayaanIconView(
                                    isPlaying ? .pause : .play,
                                    size: BayaanScale.ms(32),
                                    color: theme.text
                                )
                            }
                        }
                        .padding(BayaanScale.ms(8))
                        .background(theme.text.opacity(0.001))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(BayaanPressScaleStyle())
                    .disabled(isLoading)
                    .padding(.leading, BayaanScale.ms(20))
                    .padding(.trailing, BayaanScale.ms(12))
                    .accessibilityLabel(
                        isPlaying
                            ? tr("common:actions.pause", en: "Pause", ar: "إيقاف مؤقت")
                            : tr("common:actions.play", en: "Play", ar: "تشغيل")
                    )
                    .accessibilityIdentifier("player_play_pause_button")

                    Button {
                        player.dispatch(.skipNext)
                    } label: {
                        BayaanIconView(
                            .next,
                            size: BayaanScale.ms(16),
                            color: canNext ? theme.text : theme.textSecondary
                        )
                        .opacity(canNext ? 1.0 : 0.5)
                        .padding(BayaanScale.ms(8))
                        .background(theme.text.opacity(0.001))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(BayaanPressScaleStyle())
                    .disabled(!canNext)
                    .accessibilityLabel(tr("player:a11y.next", en: "Next", ar: "التالي"))
                    .accessibilityIdentifier("player_next_button")
                }
                .frame(maxWidth: .infinity)

                Button {
                    player.skipForward15()
                } label: {
                    PlayerSeekBadgeGlyph(
                        forward: true,
                        color: isLoading ? theme.textSecondary.opacity(0.45) : theme.text,
                        language: language,
                        isTablet: false
                    )
                    .frame(minWidth: BayaanScale.ms(28), minHeight: BayaanScale.ms(44))
                    .background(theme.text.opacity(0.001))
                    .contentShape(Rectangle())
                }
                .buttonStyle(BayaanPressScaleStyle())
                .disabled(isLoading)
                .accessibilityLabel(skipForwardLabel)
                .accessibilityIdentifier("player_seek_forward_15")
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.bottom, BayaanScale.ms(16))
            .environment(\.layoutDirection, .leftToRight)

            // 4. Exact 7-Button ControlButtons Row (`ControlButtons/index.tsx`: `paddingVertical: @ms(10)`)
            controlButtonsRow(containerWidth: containerWidth)
        }
        .padding(.horizontal, BayaanScale.ms(14))
        .padding(.top, BayaanScale.ms(14))
        .background(
            Color.black.opacity(0.001),
            in: RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
        )
        .contentShape(RoundedRectangle(cornerRadius: cardRadius, style: .continuous))
        .bayaanGlassSurface(
            in: RoundedRectangle(cornerRadius: cardRadius, style: .continuous),
            interactive: false,
            showBorder: true
        )
    }

    /// What VoiceOver reads as the value of the Repeat button (`usePlayerA11y.ts:67`).
    static func repeatModeValue(
        _ mode: RepeatMode,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        func tr(_ key: String, en: String, ar: String) -> String {
            BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
        }
        switch mode {
        case .off: return tr("player:a11y.repeatOff", en: "Off", ar: "إيقاف")
        case .all: return tr("player:a11y.repeatAll", en: "All", ar: "الكل")
        case .one: return tr("player:a11y.repeatOne", en: "One", ar: "واحد")
        case .ayahRange: return tr("sheets:repeat.range", en: "Play the range", ar: "تكرار النطاق")
        }
    }

    private func controlButtonsRow(containerWidth: CGFloat) -> some View {
        let activeBg = theme.text.opacity(0.08)
        let speedChanged = abs(player.currentPlaybackRate - 1.0) > 0.01
        let repeatActive = player.currentRepeatMode != .off || player.repeatStudio.isActive
        let timerActive = player.isSleepTimerActive
        let ambientActive = player.ambientMixer.selectedTrack != nil
        let surahControlsEnabled = supportsSurahControls
        let followAvail = surahControlsEnabled && isFollowAlongSupported
        let followLocked = followAvail && player.followAlongEnabled && !followAlongUserScrolled
        let innerCardWidth = max(0, containerWidth - (2 * BayaanScale.ms(16)) - (2 * BayaanScale.ms(14)))
        let pillSize = min(BayaanScale.ms(44), max(36, floor(innerCardWidth / 7.0)))
        let buttonRadius = BayaanScale.ms(14)
        let iconSize = BayaanScale.ms(20)

        // Exact `ControlButtons/index.tsx:247` (`justifyContent: 'space-evenly'`):
        // 8 × `Spacer(minLength: 0)` around 7 buttons guarantees symmetric spacing with ZERO overflow.
        return HStack(spacing: 0) {
            Spacer(minLength: 0)

            // 1. Reading Settings (`ControlButtons/index.tsx:115-119`: Ionicons `options-outline` @ms(20))
            GlassPillButton(size: pillSize, showBorder: false) {
                guard surahControlsEnabled else { return }
                if let openMushafLayoutAction {
                    openMushafLayoutAction()
                } else {
                    presentPlayerSheet(.displayOptions)
                }
            } content: {
                IoniconsOptionsOutlineIcon(size: iconSize, color: theme.text)
                    .opacity(surahControlsEnabled ? 1.0 : 0.35)
            }
            .disabled(!surahControlsEnabled)
            .accessibilityLabel(tr("player:a11y.displayOptions", en: "Display options", ar: "خيارات العرض"))
            .accessibilityIdentifier("player_display_options_button")

            Spacer(minLength: 0)

            // 2. Playback Speed (Native `PlaybackSpeedMenu` with localized `١٫٢٥x` & sheet fallback)
            PlaybackSpeedMenu(
                player: player,
                engine: engine,
                accessibilityIdentifier: "player_speed_menu",
                onOpenSheet: { presentPlayerSheet(.speed) }
            ) {
                Text(PlaybackSpeedSheet.formattedSpeed(player.currentPlaybackRate, engine: engine))
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    .frame(width: pillSize, height: pillSize)
                    .background(
                        speedChanged ? activeBg : theme.text.opacity(0.001),
                        in: RoundedRectangle(cornerRadius: buttonRadius, style: .continuous)
                    )
                    .contentShape(Rectangle())
            }

            Spacer(minLength: 0)

            // 3. Repeat (tap cycles `off -> all -> one -> off`; long-press opens Verse A-B Repeat Studio)
            Button {
                // The button also fires when the finger lifts after a long press.
                guard !didLongPressRepeat else {
                    didLongPressRepeat = false
                    return
                }
                player.cycleRepeatMode()
            } label: {
                BayaanIconView(
                    player.currentRepeatMode == .one ? .repeatOne : .repeat,
                    size: iconSize,
                    color: theme.text
                )
                .frame(width: pillSize, height: pillSize)
                .background(
                    repeatActive ? activeBg : theme.text.opacity(0.001),
                    in: RoundedRectangle(cornerRadius: buttonRadius, style: .continuous)
                )
                .contentShape(Rectangle())
            }
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.45)
                    .onChanged { _ in didLongPressRepeat = false }
                    .onEnded { _ in
                        guard surahControlsEnabled else { return }
                        didLongPressRepeat = true
                        presentPlayerSheet(.repeatStudio)
                    }
            )
            .buttonStyle(BayaanPressScaleStyle())
            .accessibilityLabel(tr("player:a11y.repeat", en: "Repeat", ar: "التكرار"))
            .accessibilityValue(
                Self.repeatModeValue(player.currentRepeatMode, engine: engine, language: language)
            )
            .accessibilityHint(
                surahControlsEnabled
                    ? tr("sheets:repeat.title", en: "Repeat Settings", ar: "إعدادات التكرار")
                    : ""
            )
            .accessibilityIdentifier("player_repeat_button")

            Spacer(minLength: 0)

            // 4. Sleep Timer (Native `SleepTimerMenu` with live countdown header & sheet fallback)
            SleepTimerMenu(
                player: player,
                accessibilityIdentifier: "player_sleep_timer_menu",
                onOpenSheet: { presentPlayerSheet(.sleepTimer) }
            ) {
                BayaanIconView(.timer, size: iconSize, color: theme.text, filled: timerActive)
                    .frame(width: pillSize, height: pillSize)
                    .background(
                        timerActive ? activeBg : theme.text.opacity(0.001),
                        in: RoundedRectangle(cornerRadius: buttonRadius, style: .continuous)
                    )
                    .contentShape(Rectangle())
            }

            Spacer(minLength: 0)

            // 5. Ambient Sounds Mixer
            Button {
                presentPlayerSheet(.ambient)
            } label: {
                BayaanIconView(.ambient, size: iconSize, color: theme.text, filled: ambientActive)
                    .frame(width: pillSize, height: pillSize)
                    .background(
                        ambientActive ? activeBg : theme.text.opacity(0.001),
                        in: RoundedRectangle(cornerRadius: buttonRadius, style: .continuous)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(BayaanPressScaleStyle())
            .accessibilityLabel(tr("player:a11y.ambient", en: "Ambient sounds", ar: "أصوات محيطة"))
            .accessibilityAddTraits(ambientActive ? .isSelected : [])
            .accessibilityIdentifier("player_ambient_button")

            Spacer(minLength: 0)

            // 6. Follow Along (re-locks if user scrolled away, toggles if locked, opens explainer if unavailable)
            Button {
                guard surahControlsEnabled else { return }
                handleFollowAlongTap()
            } label: {
                BayaanIconView(.locate, size: iconSize, color: theme.text)
                    // Faded as one picture, so that the ticks do not show brighter where they cross the ring.
                    .compositingGroup()
                    .opacity(followAvail ? 1.0 : 0.35)
                    .frame(width: pillSize, height: pillSize)
                    .background(
                        followLocked ? activeBg : theme.text.opacity(0.001),
                        in: RoundedRectangle(cornerRadius: buttonRadius, style: .continuous)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(BayaanPressScaleStyle())
            .disabled(!surahControlsEnabled)
            .accessibilityLabel(tr("player:a11y.followAlong", en: "Follow along", ar: "المتابعة مع التلاوة"))
            .accessibilityAddTraits(followLocked ? .isSelected : [])
            .accessibilityIdentifier("player_follow_along_button")

            Spacer(minLength: 0)

            // 7. Queue Toggle (forces immersive = false)
            GlassPillButton(size: pillSize, showBorder: false) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showQueueInline.toggle()
                    if showQueueInline {
                        isImmersive = false
                    }
                }
            } content: {
                BayaanIconView(.queue, size: iconSize, color: theme.text)
            }
            .accessibilityLabel(tr("player:a11y.queue", en: "Queue", ar: "قائمة التشغيل"))
            .accessibilityAddTraits(showQueueInline ? .isSelected : [])
            .accessibilityIdentifier("player_queue_button")

            Spacer(minLength: 0)
        }
        .padding(.vertical, BayaanScale.ms(10))
    }
}

/// Isolated leaf scrubber view driven directly by `player.timeClock` via `CALayer` + `UILabel`
/// on iOS so 5.5 Hz playback updates never invalidate `FullPlayerView` menus or transport rows.
private struct PhoneLiveScrubberView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let player: BayaanAudioPlayer

    var body: some View {
        // The native scrubber reports its own height, which grows with the text size.
        let labelSize = BayaanScale.ms(12)
        #if os(iOS)
        BayaanNativeScrubberRepresentable(
            player: player,
            primaryColor: UIColor(theme.text),
            secondaryColor: UIColor(theme.textSecondary),
            language: language,
            labelsOnTop: true,
            labelFontSize: labelSize
        )
        #else
        BayaanFallbackScrubberView(player: player, labelsOnTop: true, labelFontSize: labelSize)
        #endif
    }
}
