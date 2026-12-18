import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Deepened Light-Mode Active Surah Title Gradient (`RC-13`)

/// WCAG AA (`>= 4.5:1` against Light Cream `#FBFBF8`) jewel-toned gradient stops matching the
/// hue sequence of `M5GradientPalette.colorsHex` so active Surah titles remain crisp and legible
/// in Light Mode while Dark Mode retains luminous `M5GradientText` pastels.
public enum SurahActiveTitlePalette {
    public static let lightColorsHex: [String] = [
        "#B91C1C", "#0F766E", "#0369A1", "#15803D", "#B45309", "#4338CA",
        "#047857", "#92400E", "#BE185D", "#1D4ED8", "#166534", "#9A3412",
    ]

    public static func lightPair(for seed: Int) -> [Color] {
        let idx1 = abs(seed) % lightColorsHex.count
        let idx2 = abs(seed + 4) % lightColorsHex.count
        return [Color(bayaanHex: lightColorsHex[idx1]), Color(bayaanHex: lightColorsHex[idx2])]
    }
}

// MARK: - Exact 1:1 `SurahItem.tsx` Row (`VISUAL_SPEC_M5_M6_M7.json`)

/// Exact 1:1 native SwiftUI port of `develop-ref/components/SurahItem.tsx`:
/// - Left calligraphic glyph slot `ms(60) × ms(45)` rendering `surah_names.ttf` at `ms(20)`
///   with **ZERO octagram/star badge around the surah number**.
/// - Title formatted `"${id}. ${displayName}"` (`ms(13) Manrope-Bold`, or `16pt` in `tableColumns`).
/// - Secondary line with download ring/badge + English meaning (or verse count in Arabic UI).
/// - Third line with rewayah label or Makkah/Madinah pill (`BayaanIconView(.makkah/.madinah)`).
/// - Trailing options zone (`minWidth: ms(50)`, `maxWidth: ms(70)`) rendering animated
///   `PlayerNowPlayingIndicator` when active or Feather `more-horizontal` (`ms(18)`).
public struct SurahItemRowView<OptionsMenuContent: View>: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let surah: SurahMeta
    public let engine: any BayaanEngineProtocol
    public let isCurrentTrack: Bool
    public let isPlaying: Bool
    public let isLoved: Bool
    public let isDownloaded: Bool
    public let isDownloading: Bool
    public let downloadProgress: Double
    public let rewayatName: String?
    public let showOptionsButton: Bool
    public let tableColumns: Bool
    public let horizontalInset: CGFloat?
    public let accessibilityIdPrefix: String
    public let onPress: () -> Void
    public let onLongPress: (() -> Void)?
    public let onOptionsPress: (() -> Void)?
    @ViewBuilder public let optionsMenu: () -> OptionsMenuContent

    @State private var lastLongPressUptimeNs: UInt64 = 0

    public init(
        surah: SurahMeta,
        engine: any BayaanEngineProtocol,
        isCurrentTrack: Bool = false,
        isPlaying: Bool = false,
        isLoved: Bool = false,
        isDownloaded: Bool = false,
        isDownloading: Bool = false,
        downloadProgress: Double = 0,
        rewayatName: String? = nil,
        showOptionsButton: Bool = true,
        tableColumns: Bool = false,
        horizontalInset: CGFloat? = nil,
        accessibilityIdPrefix: String = "surah_row",
        onPress: @escaping () -> Void,
        onLongPress: (() -> Void)? = nil,
        onOptionsPress: (() -> Void)? = nil,
        @ViewBuilder optionsMenu: @escaping () -> OptionsMenuContent
    ) {
        self.surah = surah
        self.engine = engine
        self.isCurrentTrack = isCurrentTrack
        self.isPlaying = isPlaying
        self.isLoved = isLoved
        self.isDownloaded = isDownloaded
        self.isDownloading = isDownloading
        self.downloadProgress = downloadProgress
        self.rewayatName = rewayatName
        self.showOptionsButton = showOptionsButton
        self.tableColumns = tableColumns
        self.horizontalInset = horizontalInset
        self.accessibilityIdPrefix = accessibilityIdPrefix
        self.onPress = onPress
        self.onLongPress = onLongPress
        self.onOptionsPress = onOptionsPress
        self.optionsMenu = optionsMenu
    }

    public var body: some View {
        let localizedId = M5Formatting.formatInt(Int(surah.id), engine: engine)
        let displayName = M5Formatting.surahDisplayName(surah, language: language)
        let titleText = "\(localizedId). \(displayName)"
        let secondaryText = M5Formatting.surahMeaning(surah, language: language)
            ?? M5Formatting.versesCountLabel(surah.versesCount, engine: engine, language: language)
        let titleFont = BayaanFont.ui(
            size: tableColumns ? 16 : BayaanScale.ms(13),
            weight: .bold,
            language: language
        )
        let secondaryFont = BayaanFont.ui(
            size: tableColumns ? 13 : BayaanScale.ms(11),
            weight: .medium,
            language: language
        )
        let glyph = BayaanSurahCalligraphy.glyph(for: surah.id)

        HStack(spacing: 0) {
            // Left calligraphic glyph container (`w = ms(60), h = ms(45)`, ZERO star/octagram badge)
            ZStack {
                if !glyph.isEmpty {
                    Text(glyph)
                        .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(20)))
                        .foregroundStyle(isCurrentTrack ? theme.readableAccent() : theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                } else {
                    Text(surah.nameArabic)
                        .font(BayaanFont.quranArabic(size: BayaanScale.ms(16)))
                        .foregroundStyle(isCurrentTrack ? theme.readableAccent() : theme.text)
                        .lineLimit(1)
                }
            }
            .frame(width: BayaanScale.ms(60), height: BayaanScale.ms(45), alignment: .center)
            .padding(.trailing, BayaanScale.ms(4))
            .accessibilityHidden(true)

            // Center title, meaning/download line, and Makkah/Madinah pill (or rewayat subtitle)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: BayaanScale.ms(4)) {
                    if isCurrentTrack {
                        if theme.isDarkMode {
                            M5GradientText(titleText, font: titleFont, seed: Int(surah.id), lineLimit: 1)
                        } else {
                            Text(titleText)
                                .font(titleFont)
                                .lineLimit(1)
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: SurahActiveTitlePalette.lightPair(for: Int(surah.id)),
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                        }
                    } else {
                        Text(titleText)
                            .font(titleFont)
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                    }

                    if isLoved {
                        M5FeatherIconView(
                            .heart,
                            size: BayaanScale.ms(13),
                            color: theme.text,
                            lineWidth: 2.0,
                            filled: true
                        )
                    }
                }

                HStack(spacing: BayaanScale.ms(4)) {
                    if isDownloading {
                        M5CircularProgressRing(
                            progress: downloadProgress,
                            size: BayaanScale.ms(12),
                            strokeWidth: BayaanScale.ms(1.5),
                            color: theme.textSecondary
                        )
                    } else if isDownloaded {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: BayaanScale.ms(12), weight: .medium))
                            .foregroundStyle(theme.textSecondary)
                            .accessibilityHidden(true)
                    }

                    Text(secondaryText)
                        .font(secondaryFont)
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }
                .padding(.bottom, tableColumns ? 0 : BayaanScale.ms(3))

                if !tableColumns {
                    if let rewayatName, !rewayatName.isEmpty {
                        Text(rewayatName)
                            .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
                            .padding(.top, BayaanScale.ms(2))
                    } else {
                        revelationPill
                    }
                }
            }
            .padding(.leading, BayaanScale.ms(4))
            .frame(maxWidth: .infinity, alignment: .leading)

            // iPad `tableColumns` metadata columns (Revelation + Verses)
            if tableColumns {
                HStack(spacing: 6) {
                    BayaanIconView(
                        surah.revelationPlace == .makkah ? .makkah : .madinah,
                        size: 14,
                        color: theme.textSecondary,
                        secondaryColor: theme.background
                    )
                    Text(M5Formatting.revelationLabel(surah.revelationPlace, language: language))
                        .font(BayaanFont.ui(size: 14, weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }
                .frame(width: 130, alignment: .leading)

                Text(M5Formatting.formatInt(Int(surah.versesCount), engine: engine))
                    .font(BayaanFont.ui(size: 14, weight: .medium, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .frame(width: 80, alignment: .trailing)
                    .padding(.trailing, 8)
            }

            // Right options / now-playing indicator zone (`minWidth: ms(50), maxWidth: ms(70)`)
            if (showOptionsButton && hasInteractiveOptions) || isCurrentTrack {
                trailingControl
                    .frame(minWidth: BayaanScale.ms(50), maxWidth: BayaanScale.ms(70), alignment: .center)
                    .padding(.trailing, BayaanScale.ms(6))
            }
        }
        .padding(.vertical, tableColumns ? 10 : BayaanScale.ms(8))
        .padding(.leading, horizontalInset ?? (tableColumns ? 12 : BayaanScale.ms(12)))
        .padding(.trailing, tableColumns ? 8 : 0)
        .frame(minHeight: tableColumns ? 62 : nil)
        .contentShape(Rectangle())
        .onTapGesture {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now &- lastLongPressUptimeNs >= 350_000_000 else { return }
            #if os(iOS)
            BayaanHaptics.impact(.light)
            #endif
            onPress()
        }
        .modifier(SurahItemOptionalLongPressModifier(onLongPress: onLongPress, lastLongPressUptimeNs: $lastLongPressUptimeNs))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(titleText), \(secondaryText)")
        .accessibilityIdentifier("\(accessibilityIdPrefix)_\(surah.id)")
    }

    private var hasInteractiveOptions: Bool {
        OptionsMenuContent.self != EmptyView.self || onOptionsPress != nil
    }

    private var revelationPill: some View {
        HStack(spacing: BayaanScale.ms(3)) {
            BayaanIconView(
                surah.revelationPlace == .makkah ? .makkah : .madinah,
                size: BayaanScale.ms(13),
                color: theme.textSecondary,
                secondaryColor: theme.card
            )
            Text(M5Formatting.revelationLabel(surah.revelationPlace, language: language))
                .font(BayaanFont.ui(size: BayaanScale.ms(9), weight: .medium, language: language))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, BayaanScale.ms(5))
        .padding(.vertical, BayaanScale.ms(1) + 0.85)
        .background(
            theme.card.opacity(0.8),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(3), style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: BayaanScale.ms(3), style: .continuous)
                .strokeBorder(theme.border.opacity(0.1), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var trailingControl: some View {
        let iconView = Group {
            if isCurrentTrack {
                PlayerNowPlayingIndicator(isPlaying: isPlaying, surahId: Int(surah.id))
            } else {
                BayaanExtendedIconView(.featherMoreHorizontal, size: BayaanScale.ms(18), color: theme.text)
            }
        }

        if OptionsMenuContent.self != EmptyView.self {
            Menu {
                optionsMenu()
            } label: {
                iconView
                    .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                language == .ar
                    ? "خيارات \(M5Formatting.surahDisplayName(surah, language: language))"
                    : "Options for \(surah.name)"
            )
            .accessibilityIdentifier("\(accessibilityIdPrefix)_options_\(surah.id)")
        } else if let onOptionsPress {
            Button(action: onOptionsPress) {
                iconView
                    .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                language == .ar
                    ? "خيارات \(M5Formatting.surahDisplayName(surah, language: language))"
                    : "Options for \(surah.name)"
            )
            .accessibilityIdentifier("\(accessibilityIdPrefix)_options_\(surah.id)")
        } else if isCurrentTrack {
            PlayerNowPlayingIndicator(isPlaying: isPlaying, surahId: Int(surah.id))
        }
    }
}

private struct SurahItemOptionalLongPressModifier: ViewModifier {
    let onLongPress: (() -> Void)?
    @Binding var lastLongPressUptimeNs: UInt64

    func body(content: Content) -> some View {
        if let onLongPress {
            content.simultaneousGesture(
                LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                    lastLongPressUptimeNs = DispatchTime.now().uptimeNanoseconds
                    #if os(iOS)
                    BayaanHaptics.impact(.medium)
                    #endif
                    onLongPress()
                }
            )
        } else {
            content
        }
    }
}

public extension SurahItemRowView where OptionsMenuContent == EmptyView {
    init(
        surah: SurahMeta,
        engine: any BayaanEngineProtocol,
        isCurrentTrack: Bool = false,
        isPlaying: Bool = false,
        isLoved: Bool = false,
        isDownloaded: Bool = false,
        isDownloading: Bool = false,
        downloadProgress: Double = 0,
        rewayatName: String? = nil,
        showOptionsButton: Bool? = nil,
        tableColumns: Bool = false,
        horizontalInset: CGFloat? = nil,
        accessibilityIdPrefix: String = "surah_row",
        onPress: @escaping () -> Void,
        onLongPress: (() -> Void)? = nil,
        onOptionsPress: (() -> Void)? = nil
    ) {
        self.init(
            surah: surah,
            engine: engine,
            isCurrentTrack: isCurrentTrack,
            isPlaying: isPlaying,
            isLoved: isLoved,
            isDownloaded: isDownloaded,
            isDownloading: isDownloading,
            downloadProgress: downloadProgress,
            rewayatName: rewayatName,
            showOptionsButton: showOptionsButton ?? (onOptionsPress != nil),
            tableColumns: tableColumns,
            horizontalInset: horizontalInset,
            accessibilityIdPrefix: accessibilityIdPrefix,
            onPress: onPress,
            onLongPress: onLongPress,
            onOptionsPress: onOptionsPress,
            optionsMenu: { EmptyView() }
        )
    }
}

// MARK: - iPad `SurahTableHeader` (`SurahItem.tsx:266-288`)

public struct SurahTableHeaderView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public var horizontalInset: CGFloat

    public init(horizontalInset: CGFloat = 12) {
        self.horizontalInset = horizontalInset
    }

    public var body: some View {
        let track = BayaanTypographyRegistry.safeTracking(0.8, for: language)
        HStack(spacing: 0) {
            Text(language == .ar ? "السورة" : "SURAH")
                .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                .tracking(track)
                .foregroundStyle(theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(language == .ar ? "النزول" : "REVELATION")
                .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                .tracking(track)
                .foregroundStyle(theme.textSecondary)
                .frame(width: 130, alignment: .leading)

            Text(language == .ar ? "الآيات" : "VERSES")
                .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                .tracking(track)
                .foregroundStyle(theme.textSecondary)
                .frame(width: 80, alignment: .trailing)
                .padding(.trailing, 8)

            // Options column spacer matching trailingControl
            Color.clear
                .frame(width: BayaanScale.ms(62), height: 1)
        }
        .padding(.leading, horizontalInset)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.border.opacity(0.1))
                .frame(height: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("surah_table_header")
    }
}
