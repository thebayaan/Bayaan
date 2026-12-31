import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Adhkar Session Card in Continue Listening (`components/adhkar/AdhkarSessionCard.tsx` 1:1)

/// One zone of the card as a VoiceOver button, in place of the loose texts inside it.
private struct AdhkarSessionZoneAccessibility: ViewModifier {
    let label: String
    var hint = ""
    let identifier: String
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityHint(Text(verbatim: hint))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
            .accessibilityIdentifier(identifier)
    }
}

public struct AdhkarSessionCardView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanZoomNamespace) private var zoomNamespace

    public let session: AdhkarPlaybackSessionModel
    public let engine: any BayaanEngineProtocol
    public let isScreenActive: Bool
    public let tabletLayout: IpadShelfLayoutModel?
    public let zoomSourceID: String?
    public let onOpenSession: () -> Void
    public let onTogglePlayPause: () -> Void
    public let onLongPress: (() -> Void)?

    @State private var artwork: BayaanPlatformImage?

    public init(
        session: AdhkarPlaybackSessionModel,
        engine: any BayaanEngineProtocol,
        isScreenActive: Bool = true,
        tabletLayout: IpadShelfLayoutModel? = nil,
        zoomSourceID: String? = nil,
        onOpenSession: @escaping () -> Void,
        onTogglePlayPause: @escaping () -> Void,
        onLongPress: (() -> Void)? = nil
    ) {
        self.session = session
        self.engine = engine
        self.isScreenActive = isScreenActive
        self.tabletLayout = tabletLayout
        self.zoomSourceID = zoomSourceID
        self.onOpenSession = onOpenSession
        self.onTogglePlayPause = onTogglePlayPause
        self.onLongPress = onLongPress
    }

    private var cardWidth: CGFloat {
        if let tabletLayout, tabletLayout.cardWidth > 0 {
            return CGFloat(tabletLayout.cardWidth)
        }
        return BayaanScale.ms(120)
    }

    private var imageStem: String? {
        guard session.listId != "saved" else { return nil }
        if let set = engine.adhkarIllustrationForSuperCategory(session.listId) {
            return theme.isDarkMode ? set.darkKey : set.lightKey
        }
        return "\(session.listId)-\(theme.isDarkMode ? "dark" : "light")"
    }

    private var openHint: String {
        BayaanLocalizedText.t(
            engine,
            "home:adhkar.openPlaying",
            language: language,
            en: "Open the playing dhikr",
            ar: "فتح الذكر قيد التشغيل"
        )
    }

    private func toggleLabel(isActive: Bool) -> String {
        isActive
            ? BayaanLocalizedText.t(engine, "home:adhkar.pause", language: language, en: "Pause adhkar", ar: "إيقاف الأذكار مؤقتًا")
            : BayaanLocalizedText.t(engine, "home:adhkar.play", language: language, en: "Play adhkar", ar: "تشغيل الأذكار")
    }

    public var body: some View {
        let padding = BayaanScale.ms(6)
        let innerWidth = max(40, cardWidth - padding * 2)
        let radius = BayaanScale.ms(14)
        let total = max(1, session.items.count)
        let currentOneBased = min(total, Int(session.index) + 1)
        let progress = Double(currentOneBased) / Double(total)
        let leftCount = max(0, total - currentOneBased)
        let positionText = BayaanLocalizedText.tWith(
            engine,
            "home:adhkar.dhikrPosition",
            params: [
                TranslationParam(key: "current", value: engine.formatNumber(Int64(currentOneBased))),
                TranslationParam(key: "total", value: engine.formatNumber(Int64(total))),
            ],
            language: language,
            en: "Dhikr \(currentOneBased) of \(total)",
            ar: "الذكر \(currentOneBased) من \(total)"
        )
        let remainingText = BayaanLocalizedText.tPlural(
            engine,
            "home:adhkar.remaining",
            count: Int64(leftCount),
            params: [TranslationParam(key: "count", value: engine.formatNumber(Int64(leftCount)))],
            language: language,
            en: "\(leftCount) left",
            ar: leftCount == 0 ? "لم يبقَ شيء" : "بقي \(leftCount)"
        )
        let isActive = session.status == .playing || session.status == .loading

        VStack(alignment: .leading, spacing: 0) {
            // Body: image and title open the playing dhikr (`AdhkarSessionCard.tsx:124-142`)
            VStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
                ZStack {
                    theme.text.opacity(0.06)
                    if let artwork {
                        #if os(iOS)
                        Image(uiImage: artwork)
                            .resizable()
                            .scaledToFill()
                        #elseif os(macOS)
                        Image(nsImage: artwork)
                            .resizable()
                            .scaledToFill()
                        #endif
                    } else {
                        Image(systemName: session.listId == "saved" ? "bookmark.fill" : "sparkles")
                            .font(.system(size: BayaanScale.ms(26), weight: .semibold))
                            .foregroundStyle(theme.textSecondary)
                    }
                }
                .frame(width: innerWidth, height: innerWidth)
                .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous))

                Text(session.listTitle)
                    .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .semibold, language: language))
                    .tracking(BayaanTypographyRegistry.safeTracking(-0.3, for: language))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                onOpenSession()
            }
            .modifier(
                AdhkarSessionZoneAccessibility(
                    label: "\(session.listTitle), \(positionText)",
                    hint: openHint,
                    identifier: "home_adhkar_session_open",
                    action: onOpenSession
                )
            )
            .padding(.bottom, BayaanScale.ms(4))

            // Distinct rounded `playbackZone` container matching `recentCardStyles.ts:50-92`
            VStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
                HStack(spacing: BayaanScale.ms(4)) {
                    Text(positionText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(9.5), weight: .medium, language: language))
                        .tracking(BayaanTypographyRegistry.safeTracking(-0.2, for: language))
                        .foregroundStyle(theme.text.opacity(0.70))
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    if isActive {
                        HomeNowPlayingBarsView(
                            size: BayaanScale.ms(10),
                            color: theme.text,
                            isPlaying: true,
                            isScreenActive: isScreenActive
                        )
                        .frame(width: BayaanScale.ms(12), height: BayaanScale.ms(12))
                    }
                }

                HStack(spacing: BayaanScale.ms(4)) {
                    BayaanIconView(
                        isActive ? .pause : .play,
                        size: BayaanScale.ms(10),
                        color: theme.text
                    )
                    .frame(width: BayaanScale.ms(12), height: BayaanScale.ms(12))

                    GeometryReader { trackProxy in
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(theme.text.opacity(0.08))
                            Rectangle()
                                .fill(theme.text.opacity(0.35))
                                .frame(width: max(0, trackProxy.size.width * CGFloat(progress)))
                        }
                        .clipShape(Capsule())
                    }
                    .frame(height: BayaanScale.ms(3))

                    Text(remainingText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(7.5), weight: .bold, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: BayaanScale.ms(12), alignment: .trailing)
                }
                .environment(\.layoutDirection, .leftToRight)
            }
            .padding(.horizontal, BayaanScale.ms(6))
            .padding(.vertical, BayaanScale.ms(5))
            .background(
                theme.text.opacity(0.06),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous))
            .onTapGesture {
                onTogglePlayPause()
            }
            .modifier(
                AdhkarSessionZoneAccessibility(
                    label: toggleLabel(isActive: isActive),
                    identifier: "home_adhkar_session_toggle",
                    action: onTogglePlayPause
                )
            )
        }
        .padding(padding)
        .frame(width: cardWidth, alignment: .leading)
        .m5GlassCard(
            cornerRadius: radius,
            fallbackFill: theme.text.opacity(0.04),
            fallbackBorder: theme.text.opacity(0.06),
            fallbackBorderWidth: 1
        )
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .bayaanZoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: radius)
        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .modifier(HomeCardLongPressModifier(action: onLongPress))
        .task(id: imageStem ?? "none") {
            guard let stem = imageStem else {
                artwork = nil
                return
            }
            artwork = await BayaanAssetResolver.shared.loadAdhkarImageAsync(named: stem, maxPixelSize: 360)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_adhkar_session_card")
    }
}

// MARK: - Adhkar Session Options Sheet (`components/sheets/AdhkarSessionOptionsSheet.tsx` 1:1)

public struct AdhkarSessionOptionsSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let session: AdhkarPlaybackSessionModel
    public let engine: any BayaanEngineProtocol
    public let onStopSession: () -> Void

    @State private var artwork: BayaanPlatformImage?

    public init(
        session: AdhkarPlaybackSessionModel,
        engine: any BayaanEngineProtocol,
        onStopSession: @escaping () -> Void
    ) {
        self.session = session
        self.engine = engine
        self.onStopSession = onStopSession
    }

    private var imageStem: String? {
        guard session.listId != "saved" else { return nil }
        if let set = engine.adhkarIllustrationForSuperCategory(session.listId) {
            return theme.isDarkMode ? set.darkKey : set.lightKey
        }
        return "\(session.listId)-\(theme.isDarkMode ? "dark" : "light")"
    }

    public var body: some View {
        let total = max(1, session.items.count)
        let current = min(total, Int(session.index) + 1)

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            dismissAccessibilityIdentifier: "adhkar_session_options_dismiss"
        ) {
            VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
                HStack(spacing: BayaanScale.ms(12)) {
                    ZStack {
                        theme.primary.opacity(0.12)
                        if let artwork {
                            #if os(iOS)
                            Image(uiImage: artwork)
                                .resizable()
                                .scaledToFill()
                            #elseif os(macOS)
                            Image(nsImage: artwork)
                                .resizable()
                                .scaledToFill()
                            #endif
                        } else {
                            Image(systemName: session.listId == "saved" ? "bookmark.fill" : "sparkles")
                                .font(.system(size: BayaanScale.ms(18), weight: .semibold))
                                .foregroundStyle(theme.primary)
                        }
                    }
                    .frame(width: BayaanScale.ms(48), height: BayaanScale.ms(48))
                    .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))

                    VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                        Text(session.listTitle)
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                        Text(
                            BayaanLocalizedText.tWith(
                                engine,
                                "home:adhkar.dhikrPosition",
                                params: [
                                    TranslationParam(key: "current", value: engine.formatNumber(Int64(current))),
                                    TranslationParam(key: "total", value: engine.formatNumber(Int64(total))),
                                ],
                                language: language,
                                en: "Dhikr \(current) of \(total)",
                                ar: "الذكر \(current) من \(total)"
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(.horizontal, BayaanScale.ms(18))
                .padding(.top, BayaanScale.ms(4))

                // Exact `AdhkarSessionOptionsSheet.tsx`: single destructive "Stop adhkar" action
                BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                    optionButton(
                        symbol: "stop.circle",
                        label: BayaanLocalizedText.t(
                            engine,
                            "home:adhkar.stopSession",
                            language: language,
                            en: "Stop adhkar",
                            ar: "إنهاء الأذكار"
                        ),
                        destructive: true,
                        identifier: "adhkar_session_option_stop"
                    ) {
                        dismiss()
                        onStopSession()
                    }
                }
                .padding(.horizontal, BayaanScale.ms(16))
            }
            .padding(.bottom, BayaanScale.ms(20))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("adhkar_session_options_sheet")
        }
        .task(id: imageStem ?? "none") {
            guard let stem = imageStem else { return }
            artwork = await BayaanAssetResolver.shared.loadAdhkarImageAsync(named: stem, maxPixelSize: 180)
        }
    }

    private func optionButton(
        symbol: String,
        label: String,
        destructive: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        let tint: Color = destructive ? Color(bayaanHex: "#ff4444") : theme.text
        return Button(action: action) {
            HStack(spacing: BayaanScale.ms(12)) {
                Image(systemName: symbol)
                    .font(.system(size: BayaanScale.ms(17), weight: .medium))
                    .foregroundStyle(tint)
                    .frame(width: BayaanScale.ms(22))
                Text(label)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .medium, language: language))
                    .foregroundStyle(tint)
                Spacer()
            }
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(13))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}
