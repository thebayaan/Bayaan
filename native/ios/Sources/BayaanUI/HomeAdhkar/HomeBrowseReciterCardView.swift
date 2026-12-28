import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Browse / Featured Reciter Card (`components/cards/BrowseReciterCard.tsx` 1:1)

public struct HomeBrowseReciterCardView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanZoomNamespace) private var zoomNamespace
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public let reciter: CatalogReciter
    public let isFeatured: Bool
    public let tabletLayout: IpadShelfLayoutModel?
    public let engine: (any BayaanEngineProtocol)?
    public let zoomSourceID: String?
    public let onPress: () -> Void
    public let onLongPress: (() -> Void)?

    @State private var lastLongPressUptimeNs: UInt64 = 0

    public init(
        reciter: CatalogReciter,
        isFeatured: Bool = false,
        tabletLayout: IpadShelfLayoutModel? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        zoomSourceID: String? = nil,
        onPress: @escaping () -> Void,
        onLongPress: (() -> Void)? = nil
    ) {
        self.reciter = reciter
        self.isFeatured = isFeatured
        self.tabletLayout = tabletLayout
        self.engine = engine
        self.zoomSourceID = zoomSourceID
        self.onPress = onPress
        self.onLongPress = onLongPress
    }

    private var cardSize: CGSize {
        let phoneW: CGFloat = isFeatured ? BayaanScale.ms(140) : BayaanScale.ms(120)
        let phoneH: CGFloat = isFeatured ? BayaanScale.ms(160) : BayaanScale.ms(140)
        return HomeShelfSizing.cardSize(tabletLayout: tabletLayout, phoneWidth: phoneW, phoneHeight: phoneH)
    }

    private var displayName: String {
        if language == .ar, let ar = reciter.nameArabic, !ar.isEmpty {
            return ar
        }
        return reciter.name
    }

    private var rewayatSubtitle: String {
        M5Formatting.browseReciterCardSubtitle(reciter, engine: engine, language: language)
    }

    /// What the card shows under the name.
    private var spokenDetails: String {
        var parts = [rewayatSubtitle]
        if reciter.hasFollowAlongTimestamps {
            parts.append(HomeFollowAlongBadgeView.label(engine: engine, language: language))
        }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    public var body: some View {
        let size = cardSize
        let radius = BayaanScale.ms(14)
        let captionHeight: CGFloat = BayaanScale.isTablet ? 46 : BayaanScale.ms(40)
        let imageHeight = max(60, size.height - captionHeight)

        VStack(alignment: .leading, spacing: 0) {
            HomeReciterPortraitView(
                reciterId: reciter.id,
                slug: reciter.slug,
                name: reciter.name,
                imageUrl: reciter.imageUrl,
                maxPixelSize: 380
            )
            .frame(width: size.width, height: imageHeight)
            .clipped()

            VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                Text(displayName)
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(11),
                        weight: .semibold,
                        language: language
                    ))
                    .tracking(BayaanTypographyRegistry.safeTracking(-0.2, for: language))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)

                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: BayaanScale.ms(3)) {
                        if !rewayatSubtitle.isEmpty {
                            Text(rewayatSubtitle)
                                .font(BayaanFont.ui(
                                    size: BayaanScale.ms(9),
                                    weight: .regular,
                                    language: language
                                ))
                                .foregroundStyle(theme.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.80)
                        }

                        if reciter.hasFollowAlongTimestamps {
                            HomeFollowAlongBadgeView(onDarkImage: false, engine: engine)
                                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        }
                    }
                } else {
                    HStack(spacing: BayaanScale.ms(4)) {
                        if !rewayatSubtitle.isEmpty {
                            Text(rewayatSubtitle)
                                .font(BayaanFont.ui(
                                    size: BayaanScale.ms(9),
                                    weight: .regular,
                                    language: language
                                ))
                                .foregroundStyle(theme.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.80)
                        }

                        if reciter.hasFollowAlongTimestamps {
                            HomeFollowAlongBadgeView(onDarkImage: false, engine: engine)
                                .layoutPriority(1)
                        }
                    }
                }
            }
            .padding(.horizontal, BayaanScale.ms(8))
            .padding(.vertical, BayaanScale.ms(5))
            .frame(maxWidth: .infinity, minHeight: captionHeight, alignment: .leading)
        }
        .frame(minWidth: size.width, maxWidth: size.width, minHeight: size.height, alignment: .top)
        .background(
            theme.text.opacity(0.04),
            in: RoundedRectangle(cornerRadius: radius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .bayaanZoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: radius)
        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .onTapGesture {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now &- lastLongPressUptimeNs >= 350_000_000 else { return }
            onPress()
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.42).onEnded { _ in
                lastLongPressUptimeNs = DispatchTime.now().uptimeNanoseconds
                #if os(iOS)
                BayaanHaptics.impact(.light)
                #endif
                onLongPress?()
            },
            including: onLongPress == nil ? .subviews : .all
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(displayName)
        .accessibilityValue(Text(verbatim: spokenDetails))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("home_reciter_card_\(reciter.id)")
    }
}

// MARK: - Circular Reciter Card (`components/cards/CircularReciterCard.tsx` 1:1)

public struct HomeCircularReciterCardView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanZoomNamespace) private var zoomNamespace

    public let reciter: CatalogReciter
    public let tabletLayout: IpadShelfLayoutModel?
    public let engine: (any BayaanEngineProtocol)?
    public let zoomSourceID: String?
    public let onPress: () -> Void
    public let onLongPress: (() -> Void)?

    @State private var lastLongPressUptimeNs: UInt64 = 0

    public init(
        reciter: CatalogReciter,
        tabletLayout: IpadShelfLayoutModel? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        zoomSourceID: String? = nil,
        onPress: @escaping () -> Void,
        onLongPress: (() -> Void)? = nil
    ) {
        self.reciter = reciter
        self.tabletLayout = tabletLayout
        self.engine = engine
        self.zoomSourceID = zoomSourceID
        self.onPress = onPress
        self.onLongPress = onLongPress
    }

    private var columnWidth: CGFloat {
        if let tabletLayout, tabletLayout.avatarWidth > 0 {
            return CGFloat(tabletLayout.avatarWidth)
        }
        return avatarDiameter + BayaanScale.ms(6)
    }

    private var avatarDiameter: CGFloat {
        if let tabletLayout, tabletLayout.avatarWidth > 0 {
            return max(BayaanScale.ms(64), CGFloat(tabletLayout.avatarWidth) - BayaanScale.ms(6))
        }
        // RN does not scale this one.
        return 64
    }

    private var displayName: String {
        if language == .ar, let ar = reciter.nameArabic, !ar.isEmpty {
            return ar
        }
        return reciter.name
    }

    public var body: some View {
        let reciterRoleLabel = BayaanLocalizedText.t(
            engine,
            "common:terms.reciter",
            language: language,
            en: "Reciter",
            ar: "القارئ"
        )
        // What the card shows under the name.
        let spokenDetail: String = reciter.hasFollowAlongTimestamps
            ? HomeFollowAlongBadgeView.label(engine: engine, language: language)
            : reciterRoleLabel
        VStack(spacing: BayaanScale.vs(5)) {
            HomeReciterPortraitView(
                reciterId: reciter.id,
                slug: reciter.slug,
                name: reciter.name,
                imageUrl: reciter.imageUrl,
                maxPixelSize: 280
            )
            .frame(width: avatarDiameter, height: avatarDiameter)
            .clipShape(Circle())
            .overlay(
                Circle()
                    .strokeBorder(theme.text.opacity(0.06), lineWidth: 1.5)
            )

            VStack(spacing: BayaanScale.ms(reciter.hasFollowAlongTimestamps ? 2 : 1)) {
                Text(displayName)
                    .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .medium, language: language))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: columnWidth)

                if reciter.hasFollowAlongTimestamps {
                    HomeFollowAlongBadgeView(onDarkImage: false, engine: engine)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .frame(maxWidth: columnWidth)
                } else {
                    Text(reciterRoleLabel)
                        .font(BayaanFont.ui(size: BayaanScale.ms(8.5), weight: .regular, language: language))
                        .foregroundStyle(theme.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: columnWidth)
                }
            }
            .frame(maxWidth: columnWidth)
        }
        .frame(width: columnWidth)
        .bayaanZoomSource(id: zoomSourceID, in: zoomNamespace)
        .contentShape(Rectangle())
        .onTapGesture {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now &- lastLongPressUptimeNs >= 350_000_000 else { return }
            onPress()
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.42).onEnded { _ in
                lastLongPressUptimeNs = DispatchTime.now().uptimeNanoseconds
                #if os(iOS)
                BayaanHaptics.impact(.light)
                #endif
                onLongPress?()
            },
            including: onLongPress == nil ? .subviews : .all
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(displayName)
        .accessibilityValue(Text(verbatim: spokenDetail))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("home_circular_reciter_\(reciter.id)")
    }
}

// MARK: - Playlist Card (`components/cards/PlaylistCard.tsx` 1:1)

public struct HomePlaylistCardView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanZoomNamespace) private var zoomNamespace

    public let playlist: UserPlaylistRecord
    public let tabletLayout: IpadShelfLayoutModel?
    public let engine: (any BayaanEngineProtocol)?
    public let zoomSourceID: String?
    public let onPress: () -> Void

    public init(
        playlist: UserPlaylistRecord,
        tabletLayout: IpadShelfLayoutModel? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        zoomSourceID: String? = nil,
        onPress: @escaping () -> Void
    ) {
        self.playlist = playlist
        self.tabletLayout = tabletLayout
        self.engine = engine
        self.zoomSourceID = zoomSourceID
        self.onPress = onPress
    }

    private var sideLength: CGFloat {
        if let tabletLayout, tabletLayout.cardWidth > 0 {
            return CGFloat(tabletLayout.cardWidth)
        }
        return BayaanScale.ms(110)
    }

    public var body: some View {
        let accent = Color(bayaanHex: playlist.color.isEmpty ? "#6366F1" : playlist.color)
        let radius = BayaanScale.ms(14)
        let count = Int(playlist.itemCount)
        let formattedCount = engine?.formatNumber(Int64(count)) ?? "\(count)"
        let countLabel = BayaanLocalizedText.tPlural(
            engine,
            "common:counts.surahs",
            count: Int64(count),
            params: [TranslationParam(key: "count", value: formattedCount)],
            language: language,
            en: count == 1 ? "1 surah" : "\(count) surahs",
            ar: count == 0 ? "لا توجد سور" : (count == 1 ? "سورة واحدة" : (count == 2 ? "سورتان" : "\(count) سورة"))
        )

        Button(action: onPress) {
            ZStack(alignment: .bottomLeading) {
                accent.opacity(0.06)

                ZStack {
                    Circle()
                        .fill(accent.opacity(0.1))
                        .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                    BayaanIconView(.playlist, size: sideLength * 0.28, color: accent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(alignment: .leading, spacing: BayaanScale.ms(1)) {
                    Text(playlist.name)
                        .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)

                    Text(countLabel)
                        .font(BayaanFont.ui(size: BayaanScale.ms(8.5), weight: .regular, language: language))
                        .foregroundStyle(theme.textTertiary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding([.horizontal, .bottom], BayaanScale.ms(8))
                .padding(.top, BayaanScale.ms(20))
                .background(
                    LinearGradient(colors: [accent.opacity(0), accent.opacity(0.08)], startPoint: .top, endPoint: .bottom)
                )
            }
            .frame(width: sideLength, height: sideLength)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(accent.opacity(0.10), lineWidth: 1)
            )
            .bayaanZoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: radius)
        }
        .buttonStyle(BayaanHomeHeroPressStyle())
        .accessibilityLabel("\(playlist.name), \(countLabel)")
        .accessibilityIdentifier("home_playlist_card_\(playlist.id)")
    }
}

// MARK: - Rewayat Card (`components/cards/RewayatCard.tsx` 1:1)

public struct HomeRewayatCardView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanZoomNamespace) private var zoomNamespace

    public let rewayah: HomeRewayahCardModel
    public let tabletLayout: IpadShelfLayoutModel?
    public let engine: (any BayaanEngineProtocol)?
    public let zoomSourceID: String?
    public let onPress: () -> Void

    public init(
        rewayah: HomeRewayahCardModel,
        tabletLayout: IpadShelfLayoutModel? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        zoomSourceID: String? = nil,
        onPress: @escaping () -> Void
    ) {
        self.rewayah = rewayah
        self.tabletLayout = tabletLayout
        self.engine = engine
        self.zoomSourceID = zoomSourceID
        self.onPress = onPress
    }

    private var cardSize: CGSize {
        HomeShelfSizing.cardSize(
            tabletLayout: tabletLayout,
            phoneWidth: BayaanScale.ms(130),
            phoneHeight: BayaanScale.ms(110)
        )
    }

    private func localizedTeacherLabel() -> String {
        let lower = rewayah.teacher.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let peopleKey: (key: String, ar: String)? = {
            if lower.contains("nafi") { return ("nafi", "نافع") }
            if lower.contains("kathir") || lower.contains("katheer") { return ("ibnKathir", "ابن كثير") }
            if lower.contains("abu amr") || lower.contains("abi amr") { return ("abuAmr", "أبو عمرو") }
            if lower.contains("amir") || lower.contains("amer") { return ("ibnAmir", "ابن عامر") }
            if lower.contains("asim") || lower.contains("assem") { return ("asim", "عاصم") }
            if lower.contains("hamza") { return ("hamzah", "حمزة") }
            if lower.contains("kisa") { return ("kisai", "الكسائي") }
            if lower.contains("jafar") || lower.contains("ja'far") { return ("abuJafar", "أبو جعفر") }
            if lower.contains("yaqub") || lower.contains("ya'qub") || lower.contains("yakoob") { return ("yaqub", "يعقوب") }
            if lower.contains("khalaf") { return ("khalafAlBazzar", "خلف البزار") }
            return nil
        }()
        if let match = peopleKey {
            return BayaanLocalizedText.t(
                engine,
                "content:rewayat.people.\(match.key)",
                language: language,
                en: rewayah.teacher,
                ar: match.ar
            )
        }
        return rewayah.teacher
    }

    private func localizedDisplayName() -> String {
        if let engine {
            return M5Formatting.localizedRewayahName(
                slug: rewayah.slug,
                fallback: rewayah.displayName,
                engine: engine,
                language: language
            )
        }
        return M5Formatting.localizedRewayahName(
            slug: rewayah.slug,
            fallback: rewayah.displayName,
            optionalEngine: nil,
            language: language
        )
    }

    public var body: some View {
        let size = cardSize
        let radius = BayaanScale.ms(14)
        let count = Int(rewayah.reciterCount)
        let formattedCount = engine?.formatNumber(Int64(count)) ?? "\(count)"
        let countLabel = BayaanLocalizedText.tPlural(
            engine,
            "common:counts.reciters",
            count: Int64(count),
            params: [TranslationParam(key: "count", value: formattedCount)],
            language: language,
            en: count == 1 ? "1 reciter" : "\(count) reciters",
            ar: count == 0 ? "لا يوجد قرّاء" : (count == 1 ? "قارئ واحد" : (count == 2 ? "قارئان" : "\(count) قارئ"))
        )
        let teacherRaw = localizedTeacherLabel()
        let teacherLabel = language.isRTL ? teacherRaw : teacherRaw.uppercased()
        let nameLabel = localizedDisplayName()

        Button(action: onPress) {
            VStack(alignment: .leading, spacing: 0) {
                Text(teacherLabel)
                    .font(BayaanFont.ui(size: BayaanScale.ms(9), weight: .semibold, language: language))
                    .tracking(BayaanTypographyRegistry.safeTracking(0.8, for: language))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)

                Spacer(minLength: BayaanScale.ms(6))

                Text(nameLabel)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text(countLabel)
                    .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .regular, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .padding(.top, BayaanScale.ms(2))
            }
            .padding(BayaanScale.ms(12))
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(
                theme.text.opacity(0.06),
                in: RoundedRectangle(cornerRadius: radius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(theme.text.opacity(0.08), lineWidth: 1)
            )
            .bayaanZoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: radius)
        }
        .buttonStyle(BayaanHomeHeroPressStyle())
        .accessibilityLabel("\(teacherRaw), \(nameLabel), \(countLabel)")
        .accessibilityIdentifier("home_rewayah_card_\(rewayah.slug)")
    }
}
