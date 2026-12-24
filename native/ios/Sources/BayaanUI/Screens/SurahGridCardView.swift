import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Vibrant Mesh Surah Card (`develop-ref/components/cards/SurahCard.tsx` 1:1)

/// A card button whose long-press runs its own action, and then not the tap as well.
struct SurahCardButton<Label: View>: View {
    let scaleTo: CGFloat
    let onTap: () -> Void
    let onLongPress: (() -> Void)?
    let longPressActionName: String
    @ViewBuilder let label: () -> Label

    @State private var didLongPress = false

    var body: some View {
        let button = Button {
            // A button also fires when the finger lifts after a long-press.
            guard !didLongPress else {
                didLongPress = false
                return
            }
            onTap()
        } label: {
            label()
        }
        .buttonStyle(BayaanPressScaleStyle(scaleTo: scaleTo))

        if let onLongPress {
            button
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.5)
                        .onChanged { _ in didLongPress = false }
                        .onEnded { _ in
                            didLongPress = true
                            #if os(iOS)
                            BayaanHaptics.impact(.medium)
                            #endif
                            onLongPress()
                        }
                )
                .accessibilityAction(named: Text(verbatim: longPressActionName)) { onLongPress() }
        } else {
            button
        }
    }
}

public struct SurahGridCardView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let surah: SurahMeta
    public let theme: BayaanTheme
    public let language: LanguageCode
    public let engine: (any BayaanEngineProtocol)?
    public let isCurrentTrack: Bool
    public let isPlaying: Bool
    public let isLoved: Bool
    public let isDownloaded: Bool
    public let isDownloading: Bool
    public let downloadProgress: Double
    public let onTap: () -> Void
    public let onPlayAudio: () -> Void
    public let onOpenMushaf: (() -> Void)?
    public let optionsMenu: OptionsMenuModel?
    public let onLongPress: (() -> Void)?

    /// Long-press, first match wins:
    /// - `onLongPress` runs that action, which should be playback (`SurahsView.tsx`).
    /// - `optionsMenu` opens the options, which the card then also offers from a `•••` button.
    /// - Otherwise a small menu: Read in Mushaf (only with `onOpenMushaf`), Play and Share.
    public init(
        surah: SurahMeta,
        theme: BayaanTheme,
        language: LanguageCode = .en,
        engine: (any BayaanEngineProtocol)? = nil,
        isCurrentTrack: Bool = false,
        isPlaying: Bool = false,
        isLoved: Bool = false,
        isDownloaded: Bool = false,
        isDownloading: Bool = false,
        downloadProgress: Double = 0,
        onTap: @escaping () -> Void,
        onPlayAudio: @escaping () -> Void,
        onOpenMushaf: (() -> Void)? = nil,
        optionsMenu: OptionsMenuModel? = nil,
        onLongPress: (() -> Void)? = nil
    ) {
        self.surah = surah
        self.theme = theme
        self.language = language
        self.engine = engine
        self.isCurrentTrack = isCurrentTrack
        self.isPlaying = isPlaying
        self.isLoved = isLoved
        self.isDownloaded = isDownloaded
        self.isDownloading = isDownloading
        self.downloadProgress = downloadProgress
        self.onTap = onTap
        self.onPlayAudio = onPlayAudio
        self.onOpenMushaf = onOpenMushaf
        self.optionsMenu = optionsMenu
        self.onLongPress = onLongPress
    }

    private var idString: String {
        engine.map { M5Formatting.formatInt(Int(surah.id), engine: $0) } ?? "\(surah.id)"
    }

    private var displayName: String {
        M5Formatting.surahDisplayName(surah, language: language)
    }

    private var secondaryLabel: String {
        M5Formatting.surahMeaning(surah, language: language)
            ?? engine.map {
                M5Formatting.versesCountLabel(surah.versesCount, engine: $0, language: language, key: "common:counts.ayahs")
            }
            ?? "\(surah.versesCount) verses"
    }

    /// With options, the bars take the place of the `•••` button and are drawn by it.
    private var showsPlayingBars: Bool {
        isCurrentTrack && optionsMenu == nil
    }

    public var body: some View {
        interactiveCard
            .overlay(alignment: .bottomTrailing) {
                if let optionsMenu {
                    optionsButton(optionsMenu)
                }
            }
    }

    @ViewBuilder
    private var interactiveCard: some View {
        if let onLongPress {
            cardButton(
                onLongPress: onLongPress,
                longPressActionName: localized("home:surahItem.a11yPlayAction", en: "Play", ar: "تشغيل")
            )
        } else if let optionsMenu {
            if BayaanOptionsMenuPlatform.prefersNativeMenu(horizontalSizeClass: horizontalSizeClass) {
                OptionsMenuView(model: optionsMenu, trigger: .longPress, forceNativeMenu: true) {
                    cardButton()
                }
            } else {
                cardButton(
                    onLongPress: { sheetCoordinator?.present(.surahOptions(model: optionsMenu)) },
                    longPressActionName: moreOptionsLabel
                )
            }
        } else {
            cardButton()
                .contextMenu { defaultMenu }
        }
    }

    private func cardButton(
        onLongPress: (() -> Void)? = nil,
        longPressActionName: String = ""
    ) -> some View {
        SurahCardButton(
            scaleTo: 0.96,
            onTap: onTap,
            onLongPress: onLongPress,
            longPressActionName: longPressActionName
        ) {
            cardFace
        }
        .accessibilityLabel("\(idString). \(displayName), \(secondaryLabel)")
        .accessibilityIdentifier("surah_card_\(surah.id)")
    }

    private func optionsButton(_ model: OptionsMenuModel) -> some View {
        OptionsMenuView(
            model: model,
            accessibilityLabel: moreOptionsLabel,
            accessibilityIdentifier: "surah_card_options_\(surah.id)",
            labelToken: isCurrentTrack ? "playing-\(isPlaying)" : nil
        ) {
            Group {
                if isCurrentTrack {
                    PlayerNowPlayingIndicator(isPlaying: isPlaying, surahId: Int(surah.id))
                } else {
                    BayaanExtendedIconView(
                        .featherMoreHorizontal,
                        size: BayaanScale.ms(16),
                        color: theme.textSecondary
                    )
                }
            }
            .padding(BayaanScale.ms(6))
            .frame(
                minWidth: BayaanScale.ms(40),
                minHeight: BayaanScale.ms(36),
                alignment: .bottomTrailing
            )
            .contentShape(Rectangle())
        }
    }

    @ViewBuilder
    private var defaultMenu: some View {
        if let onOpenMushaf {
            Button(
                localized("sheets:whichAyah.openMushaf", en: "Open in mushaf", ar: "افتح في المصحف"),
                systemImage: "book.pages",
                action: onOpenMushaf
            )
        }
        Button(language == .ar ? "تشغيل التلاوة" : "Play Recitation", systemImage: "play.fill", action: onPlayAudio)
        if let engine {
            Button(
                localized("common:actions.share", en: "Share", ar: "مشاركة"),
                systemImage: "square.and.arrow.up"
            ) {
                let url = engine.shareSurahUrl(surah: surah.id, ayah: nil)
                BayaanAnalytics.track(.shareCreated(url: url))
                M5ShareSheetPresenter.present(items: [url])
            }
        }
    }

    private var moreOptionsLabel: String {
        localized("home:surahItem.moreOptions", en: "More options", ar: "خيارات إضافية")
    }

    private func localized(_ key: String, en: String, ar: String) -> String {
        BayaanLocalizedText.t(engine, key, language: language, en: en, ar: ar)
    }

    private var cardFace: some View {
        let meshPalette: BayaanMeshPalette = {
            if let engine {
                let rust = engine.meshPaletteForSurah(surah.id)
                if rust.colors.count >= 4 {
                    return BayaanMeshPalette(rust.colors[0], rust.colors[1], rust.colors[2], rust.colors[3])
                }
            }
            return SurahMeshPalettes.palette(forSurah: Int(surah.id))
        }()
        let radius = BayaanScale.ms(20)

        let surahAccent = Color(bayaanHex: meshPalette.c0)
        return ZStack {
            SurahGradientMesh(palette: meshPalette, isDark: theme.isDarkMode)

            // Top-left plain Surah Number (NO octagram badge!) & Top-right Makkah/Madinah glyph
            VStack {
                HStack(alignment: .top) {
                    Text(idString)
                        .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .bold, language: language))
                        .foregroundStyle(theme.text)
                        .frame(minWidth: BayaanScale.ms(16), minHeight: BayaanScale.ms(16))

                    Spacer()

                    BayaanIconView(
                        surah.revelationPlace == .makkah ? .makkah : .madinah,
                        size: BayaanScale.ms(15),
                        color: theme.text.opacity(0.90),
                        secondaryColor: theme.background
                    )
                    .padding(BayaanScale.ms(3))
                    .opacity(0.80)
                }
                Spacer()

                // Bottom status row (heart/download left, animated NowPlayingIndicator right)
                if isLoved || isDownloaded || isDownloading || showsPlayingBars {
                    HStack(spacing: BayaanScale.ms(4)) {
                        if isLoved {
                            M5FeatherIconView(.heart, size: BayaanScale.ms(11), color: theme.text, filled: true)
                        }
                        if isDownloading {
                            M5CircularProgressRing(
                                progress: downloadProgress,
                                size: BayaanScale.ms(11),
                                strokeWidth: 1.5,
                                color: theme.textSecondary
                            )
                        } else if isDownloaded {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: BayaanScale.ms(11)))
                                .foregroundStyle(theme.textSecondary)
                        }
                        Spacer()
                        if showsPlayingBars {
                            PlayerNowPlayingIndicator(isPlaying: isPlaying, surahId: Int(surah.id))
                        }
                    }
                }
            }
            .padding(BayaanScale.ms(4))

            // Center Calligraphy + 30% Divider + Name + Meaning
            VStack(spacing: 0) {
                Text(BayaanSurahCalligraphy.glyph(for: surah.id))
                    .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(26)))
                    .foregroundStyle(isCurrentTrack ? theme.readableAccent() : theme.text)
                    .shadow(color: .black.opacity(0.10), radius: 2, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.bottom, BayaanScale.ms(2))

                GeometryReader { divGeo in
                    Rectangle()
                        .fill(surahAccent.opacity(0.15))
                        .frame(width: divGeo.size.width * 0.30, height: 1)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .frame(height: 1)
                .padding(.vertical, BayaanScale.ms(2))

                if isCurrentTrack {
                    M5GradientText(
                        displayName,
                        font: BayaanFont.ui(size: BayaanScale.ms(12), weight: .bold, language: language),
                        seed: Int(surah.id)
                    )
                } else {
                    Text(displayName)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .bold, language: language))
                        .tracking(BayaanTypographyRegistry.safeTracking(0.2, for: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                }

                Text(secondaryLabel)
                    .font(BayaanFont.ui(size: BayaanScale.ms(9), weight: .medium, language: language))
                    .tracking(BayaanTypographyRegistry.safeTracking(0.1, for: language))
                    .foregroundStyle(theme.textSecondary.opacity(0.90))
                    .lineLimit(1)
            }
            .padding(BayaanScale.ms(6))
        }
        .frame(height: BayaanScale.ms(120))
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

// MARK: - Makkah (Kaaba) & Madinah (Green Dome) Vector Glyphs (Preserved Public Compatibility)

public struct RevelationPlaceGlyph: View {
    public let place: RevelationPlace
    public let size: CGFloat
    public let color: Color
    public let secondaryColor: Color

    public init(place: RevelationPlace, size: CGFloat, color: Color, secondaryColor: Color = .clear) {
        self.place = place
        self.size = size
        self.color = color
        self.secondaryColor = secondaryColor
    }

    public var body: some View {
        BayaanIconView(
            place == .makkah ? .makkah : .madinah,
            size: size,
            color: color,
            secondaryColor: secondaryColor
        )
    }
}
