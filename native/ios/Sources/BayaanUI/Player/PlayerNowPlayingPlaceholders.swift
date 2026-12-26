import BayaanCoreModels
import SwiftUI

// MARK: - Adhkar / Non-Surah Now-Playing View

internal struct PlayerAdhkarNowPlayingView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let track: AudioTrack
    let engine: (any BayaanEngineProtocol)?
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0
    var onTapBackground: (() -> Void)? = nil

    var body: some View {
        let title = BayaanPlayerStudyL10n.localizedTrackTitle(track, engine: engine, language: language)
        let artist = BayaanPlayerStudyL10n.localizedTrackArtist(track, engine: engine, language: language)
        let subtitle: String = {
            if !track.subtitle.isEmpty && track.subtitle != track.title && track.subtitle != track.artist {
                return track.subtitle
            }
            if track.source == .adhkar {
                return BayaanPlayerStudyL10n.t("common:terms.adhkar", engine: engine, language: language, en: "Adhkar", ar: "الأذكار")
            }
            return ""
        }()

        VStack(spacing: BayaanScale.ms(16)) {
            Spacer(minLength: 0)

            ZStack {
                Circle()
                    .fill(theme.text.opacity(0.06))
                    .frame(width: BayaanScale.ms(88), height: BayaanScale.ms(88))
                Image(systemName: track.source == .adhkar ? "hands.sparkles" : "waveform")
                    .font(.system(size: BayaanScale.ms(34), weight: .regular))
                    .foregroundStyle(theme.readableAccent())
            }

            VStack(spacing: BayaanScale.ms(6)) {
                Text(title)
                    .font(BayaanFont.ui(size: BayaanScale.ms(20), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)

                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }

                if !artist.isEmpty && artist != title && artist != subtitle {
                    Text(artist)
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary.opacity(0.80))
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, BayaanScale.ms(28))

            Spacer(minLength: 0)
        }
        .padding(.top, topInset)
        .padding(.bottom, bottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            onTapBackground?()
        }
        .accessibilityIdentifier("player_adhkar_now_playing")
    }
}

// MARK: - Untagged Upload Placeholder (`UploadPlaceholder.tsx`)

public struct PlayerUploadPlaceholderView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let track: AudioTrack
    public let engine: (any BayaanEngineProtocol)?
    public let onEditDetails: (() -> Void)?

    public init(
        track: AudioTrack,
        engine: (any BayaanEngineProtocol)? = nil,
        onEditDetails: (() -> Void)? = nil
    ) {
        self.track = track
        self.engine = engine
        self.onEditDetails = onEditDetails
    }

    public var body: some View {
        VStack(spacing: BayaanScale.ms(16)) {
            BayaanIconView(.microphone, size: BayaanScale.ms(48), color: theme.textSecondary)
            Text(
                BayaanPlayerStudyL10n.t(
                    "player:uploadPlaceholder.hint",
                    engine: engine,
                    language: language,
                    en: "Tag this recitation to see surah text and details",
                    ar: "صنّف هذه التلاوة لعرض نص السورة وتفاصيلها"
                )
            )
            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
            .foregroundStyle(theme.textSecondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, BayaanScale.ms(32))
            if let onEditDetails {
                Button {
                    onEditDetails()
                } label: {
                    HStack(spacing: BayaanScale.ms(8)) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: BayaanScale.ms(14), weight: .semibold))
                        Text(
                            BayaanPlayerStudyL10n.t(
                                "player:uploadPlaceholder.editDetails",
                                engine: engine,
                                language: language,
                                en: "Edit Details",
                                ar: "تعديل التفاصيل"
                            )
                        )
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                    }
                    .foregroundStyle(theme.text)
                    .padding(.horizontal, BayaanScale.ms(20))
                    .padding(.vertical, BayaanScale.ms(10))
                    .background(theme.groupedCardColor, in: Capsule())
                }
                .buttonStyle(BayaanPressScaleStyle())
                .padding(.top, BayaanScale.ms(4))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("player_upload_placeholder")
    }
}
