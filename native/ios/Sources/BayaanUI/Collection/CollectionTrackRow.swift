import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

/// Clears the long-press flag after each release, whether or not the button's action ran, and on the
/// next touch, in case a cancelled press left it set.
struct CollectionLongPressButtonStyle: ButtonStyle {
    @Binding var didLongPress: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onChange(of: configuration.isPressed) { _, isPressed in
                guard !isPressed else {
                    didLongPress = false
                    return
                }
                Task { @MainActor in didLongPress = false }
            }
    }
}

// MARK: - Production `TrackItem` Row (`components/TrackItem.tsx` 1:1)

public struct CollectionTrackRow: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.collectionWindowWidth) private var windowWidth

    public let surahId: UInt16
    public let surahName: String
    public let reciterId: String
    public let reciterSlug: String?
    public let reciterName: String
    public let reciterImageUrl: String?
    public let rewayatLabel: String?
    public let isDownloaded: Bool
    public let isDownloading: Bool
    public let downloadProgress: Double
    public let isCurrentTrack: Bool
    /// Whether the current track is playing or buffering; ignored for other rows.
    public let isPlaying: Bool
    public let optionsMenuModel: OptionsMenuModel?
    public let onPhoneOptionsFallback: (() -> Void)?
    public let accessibilityId: String?
    public let onPress: () -> Void

    @State private var didLongPress = false

    public init(
        surahId: UInt16,
        surahName: String,
        reciterId: String,
        reciterSlug: String? = nil,
        reciterName: String,
        reciterImageUrl: String? = nil,
        rewayatLabel: String? = nil,
        isDownloaded: Bool = false,
        isDownloading: Bool = false,
        downloadProgress: Double = 0,
        isCurrentTrack: Bool = false,
        isPlaying: Bool = true,
        optionsMenuModel: OptionsMenuModel? = nil,
        onPhoneOptionsFallback: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        onPress: @escaping () -> Void
    ) {
        self.surahId = surahId
        self.surahName = surahName
        self.reciterId = reciterId
        self.reciterSlug = reciterSlug
        self.reciterName = reciterName
        self.reciterImageUrl = reciterImageUrl
        self.rewayatLabel = rewayatLabel
        self.isDownloaded = isDownloaded
        self.isDownloading = isDownloading
        self.downloadProgress = downloadProgress
        self.isCurrentTrack = isCurrentTrack
        self.isPlaying = isPlaying
        self.optionsMenuModel = optionsMenuModel
        self.onPhoneOptionsFallback = onPhoneOptionsFallback
        self.accessibilityId = accessibilityId
        self.onPress = onPress
    }

    public var body: some View {
        let inset = Self.tabletInset(
            isTablet: BayaanScale.isTablet,
            isRegularWidth: horizontalSizeClass == .regular,
            windowWidth: windowWidth
        )
        HStack(spacing: 0) {
            playZone
            if let optionsMenuModel {
                optionsButton(optionsMenuModel)
            }
        }
        .background(theme.background)
        .clipShape(RoundedRectangle(cornerRadius: inset > 0 ? 12 : 0, style: .continuous))
        .padding(.horizontal, inset)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(accessibilityId ?? "collection_track_row_\(surahId)")
    }

    /// The same options open from the button and from a long press on the row.
    @ViewBuilder
    private var playZone: some View {
        if let optionsMenuModel {
            let usesNativeMenu = BayaanOptionsMenuPlatform.prefersNativeMenu(
                horizontalSizeClass: horizontalSizeClass,
                trigger: .longPress
            )
            OptionsMenuView(
                model: optionsMenuModel,
                trigger: .longPress,
                onPhoneFallback: onPhoneOptionsFallback
            ) {
                playButton
            }
            // A button still fires when a long press ends; a native context menu cancels it by itself.
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.40).onEnded { _ in didLongPress = true },
                including: usesNativeMenu ? .subviews : .all
            )
        } else {
            playButton
        }
    }

    private var playButton: some View {
        Button {
            guard !didLongPress else { return }
            #if os(iOS)
            BayaanHaptics.impact(.light)
            #endif
            onPress()
        } label: {
            playLabel
        }
        .buttonStyle(CollectionLongPressButtonStyle(didLongPress: $didLongPress))
        .accessibilityLabel(
            Self.accessibilityText(
                surahId: surahId,
                surahName: surahName,
                reciterName: reciterName,
                rewayatLabel: rewayatLabel,
                isPlaying: isCurrentTrack && isPlaying,
                language: language
            )
        )
        .accessibilityHint(
            CollectionCategoryKind.tOpt(
                nil,
                "home:surahItem.a11yPlayHint",
                language: language,
                en: "Plays the surah",
                ar: "يشغّل السورة"
            )
        )
    }

    private var playLabel: some View {
        HStack(spacing: BayaanScale.ms(12)) {
            CollectionReciterImageView(
                reciterId: reciterId,
                slug: reciterSlug,
                name: reciterName,
                imageUrl: reciterImageUrl,
                size: BayaanScale.ms(50),
                cornerRadius: BayaanScale.ms(10),
                placeholderIconSize: BayaanScale.ms(20)
            )

            VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                titleLine
                reciterLine
                if let rewayatLabel, !rewayatLabel.isEmpty {
                    Text(rewayatLabel)
                        .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary.opacity(0.85))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)
        }
        .padding(.vertical, BayaanScale.ms(8))
        .padding(.leading, BayaanScale.ms(18))
        .contentShape(Rectangle())
    }

    private var titleLine: some View {
        HStack(spacing: BayaanScale.ms(6)) {
            Text(verbatim: Self.titleText(surahId: surahId, surahName: surahName, language: language))
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                .foregroundStyle(isCurrentTrack ? theme.readableAccent() : theme.text)
                .lineLimit(1)

            // The Arabic name is already the title in Arabic.
            if language != .ar, surahId != 0 {
                Text(BayaanSurahCalligraphy.glyph(for: surahId))
                    .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(16)))
                    .foregroundStyle(isCurrentTrack ? theme.readableAccent() : theme.text)
                    .lineLimit(1)
            }
        }
    }

    private var reciterLine: some View {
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
                    .font(.system(size: BayaanScale.ms(12)))
                    .foregroundStyle(theme.textSecondary)
            }
            Text(reciterName)
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
        }
    }

    private func optionsButton(_ model: OptionsMenuModel) -> some View {
        OptionsMenuView(
            model: model,
            trigger: .tap,
            accessibilityLabel: language == .ar ? "خيارات إضافية" : "More options",
            accessibilityIdentifier: accessibilityId.map { "\($0)_options" },
            labelToken: "\(isCurrentTrack)|\(isPlaying)",
            onPhoneFallback: onPhoneOptionsFallback
        ) {
            optionsIcon
                .frame(width: BayaanScale.ms(52), height: BayaanScale.ms(50))
                .contentShape(Rectangle())
        }
        .accessibilityHint(
            CollectionCategoryKind.tOpt(
                nil,
                "home:surahItem.moreOptionsHint",
                language: language,
                en: "Opens menu with additional actions for this Surah",
                ar: "يفتح قائمة بإجراءات إضافية لهذه السورة"
            )
        )
        .padding(.trailing, BayaanScale.ms(6))
    }

    @ViewBuilder
    private var optionsIcon: some View {
        if isCurrentTrack {
            PlayerNowPlayingIndicator(isPlaying: isPlaying, surahId: Int(surahId))
        } else {
            Image(systemName: "ellipsis")
                .font(.system(size: BayaanScale.ms(16), weight: .medium))
                .foregroundStyle(theme.text)
        }
    }

    /// Only the number is localized: `localizeDigits` would also change the full stop. An upload
    /// without a surah has no number.
    nonisolated static func titleText(surahId: UInt16, surahName: String, language: LanguageCode) -> String {
        guard surahId != 0 else { return surahName }
        return "\(ListeningFormatting.localizeDigits("\(surahId)", language: language)). \(surahName)"
    }

    nonisolated static func accessibilityText(
        surahId: UInt16,
        surahName: String,
        reciterName: String,
        rewayatLabel: String?,
        isPlaying: Bool,
        language: LanguageCode
    ) -> String {
        // An upload without a surah has only its own title.
        let name = surahId == 0
            ? surahName
            : BayaanPlayerStudyL10n.tWith(
                "home:surahItem.a11yName",
                params: [TranslationParam(key: "name", value: surahName)],
                language: language,
                en: "Surah {{name}}",
                ar: "سورة {{name}}"
            )
        let playing = isPlaying
            ? CollectionCategoryKind.tOpt(
                nil,
                "home:surahItem.a11yPlaying",
                language: language,
                en: "currently playing",
                ar: "قيد التشغيل"
            )
            : ""
        let separator = CollectionCategoryKind.tOpt(
            nil,
            "home:surahItem.a11ySeparator",
            language: language,
            en: ", ",
            ar: "، "
        )
        return [name, reciterName, rewayatLabel ?? "", playing]
            .filter { !$0.isEmpty }
            .joined(separator: separator)
    }

    /// Page margin around an iPad row (`TrackItem.tsx` `tabletInset`); compact windows keep the phone layout.
    nonisolated static func tabletInset(isTablet: Bool, isRegularWidth: Bool, windowWidth: CGFloat?) -> CGFloat {
        guard isTablet else { return 0 }
        guard let windowWidth else { return isRegularWidth ? 24 : 0 }
        if windowWidth < 600 { return 0 }
        return windowWidth >= TabletPlayerMetrics.expandedMinWidth ? 32 : 24
    }
}
