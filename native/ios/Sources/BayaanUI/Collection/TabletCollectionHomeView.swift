import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

/// Exact 1:1 SwiftUI port of `Bayaan/components/cards/PlaylistCard.tsx`.
public struct CollectionPlaylistCard: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.layoutDirection) private var layoutDirection

    public let name: String
    public let itemCount: Int
    public let colorHex: String
    public let cardSize: CGFloat
    public let surahCountLabel: String
    public let onPress: () -> Void

    public init(
        name: String,
        itemCount: Int,
        colorHex: String,
        cardSize: CGFloat = 150,
        surahCountLabel: String,
        onPress: @escaping () -> Void
    ) {
        self.name = name
        self.itemCount = itemCount
        self.colorHex = colorHex
        self.cardSize = cardSize
        self.surahCountLabel = surahCountLabel
        self.onPress = onPress
    }

    public var body: some View {
        let accent = Color(bayaanHex: colorHex)
        let iconSize = cardSize * 0.28

        Button(action: onPress) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
                    .fill(accent.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
                            .strokeBorder(accent.opacity(0.10), lineWidth: 1)
                    )

                VStack {
                    Spacer(minLength: 0)
                    ZStack {
                        Circle()
                            .fill(accent.opacity(0.10))
                            .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                        BayaanIconView(.playlist, size: iconSize, color: accent)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(alignment: .leading, spacing: BayaanScale.ms(1)) {
                    Text(name)
                        .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                    Text(surahCountLabel)
                        .font(BayaanFont.ui(size: BayaanScale.ms(9.5), weight: .regular, language: language))
                        .foregroundStyle(theme.textTertiary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, BayaanScale.ms(8))
                .padding(.bottom, BayaanScale.ms(8))
                .padding(.top, BayaanScale.ms(20))
                .background(
                    LinearGradient(
                        colors: [.clear, accent.opacity(0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
            .frame(width: cardSize, height: cardSize)
            .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous))
        }
        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.97))
    }
}

/// Exact 1:1 iPad `TabletCollectionHome` (`components/collection/TabletCollectionHome.tsx`):
/// - `28pt Manrope-Bold` header + `44x44` circular `+` button, a menu on iPad (`AddToCollectionSheet`)
/// - Responsive `margin`/`gap` (`>=1280: 40/24`, `>=900: 32/20`, `<900: 24/16`)
/// - Tinted category tile grid (`minCardWidth: 200`, `minColumns: 2`, `minHeight: 88`, `r14`, `tint@0.12`)
/// - Horizontal Playlists shelf (`minCardWidth: 150`, `peek: 0.3`) rendered ONLY when `!playlists.isEmpty`
public struct TabletCollectionHomeView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.layoutDirection) private var layoutDirection

    public let engine: any BayaanEngineProtocol
    public let title: String
    public let categoryCounts: [CollectionCategoryKind: Int]
    public let playlists: [UserPlaylist]
    public let windowWidth: CGFloat?
    public let onUploadRecitation: () -> Void
    public let onCreatePlaylist: () -> Void
    public let onAddFavoriteReciter: () -> Void
    public let onSelectCategory: (CollectionCategoryKind) -> Void
    public let onSelectPlaylist: (UserPlaylist) -> Void
    public let onSeeAllPlaylists: () -> Void

    public init(
        engine: any BayaanEngineProtocol,
        title: String,
        categoryCounts: [CollectionCategoryKind: Int],
        playlists: [UserPlaylist],
        windowWidth: CGFloat? = nil,
        onUploadRecitation: @escaping () -> Void,
        onCreatePlaylist: @escaping () -> Void,
        onAddFavoriteReciter: @escaping () -> Void,
        onSelectCategory: @escaping (CollectionCategoryKind) -> Void,
        onSelectPlaylist: @escaping (UserPlaylist) -> Void,
        onSeeAllPlaylists: @escaping () -> Void
    ) {
        self.engine = engine
        self.title = title
        self.categoryCounts = categoryCounts
        self.playlists = playlists
        self.windowWidth = windowWidth
        self.onUploadRecitation = onUploadRecitation
        self.onCreatePlaylist = onCreatePlaylist
        self.onAddFavoriteReciter = onAddFavoriteReciter
        self.onSelectCategory = onSelectCategory
        self.onSelectPlaylist = onSelectPlaylist
        self.onSeeAllPlaylists = onSeeAllPlaylists
    }

    private func spacing(for effectiveWindowWidth: CGFloat) -> (margin: CGFloat, gap: CGFloat) {
        if effectiveWindowWidth >= 1280 { return (40, 24) }
        if effectiveWindowWidth >= 900 { return (32, 20) }
        return (24, 16)
    }

    private func gridLayout(paneWidth: CGFloat, margin: CGFloat, gap: CGFloat) -> (columns: Int, itemWidth: CGFloat) {
        let available = max(200, paneWidth - margin * 2)
        let cols = max(2, Int(floor((available + gap) / (200 + gap))))
        let width = (available - gap * CGFloat(cols - 1)) / CGFloat(cols)
        return (cols, max(160, width))
    }

    private func shelfCardWidth(paneWidth: CGFloat, margin: CGFloat, gap: CGFloat) -> CGFloat {
        let available = max(200, paneWidth - margin)
        let visible = max(2, Int(floor((available + gap) / (150 + gap))))
        let width = (available - gap * CGFloat(visible)) / (CGFloat(visible) + 0.3)
        return max(140, width)
    }

    private func chunkedCategories(columns: Int) -> [[CollectionCategoryKind]] {
        let all = CollectionCategoryKind.allCases
        let step = max(1, columns)
        return stride(from: 0, to: all.count, by: step).map { start in
            Array(all[start..<min(start + step, all.count)])
        }
    }

    private var addTitle: String {
        CollectionCategoryKind.t(
            engine,
            "collection:collectionScreen.addToCollection",
            fallback: "Add to Collection",
            arFallback: "إضافة إلى مكتبتي",
            language: language
        )
    }

    /// The three choices of `AddToCollectionSheet.tsx`, anchored to the button on iPad.
    private var addMenu: some View {
        Menu {
            Section(addTitle) {
                addMenuItem(
                    "sheets:addToCollection.uploadRecitation",
                    en: "Upload Recitation",
                    ar: "رفع تلاوة",
                    systemImage: "mic",
                    action: onUploadRecitation
                )
                addMenuItem(
                    "sheets:addToCollection.createPlaylist",
                    en: "Create New Playlist",
                    ar: "إنشاء قائمة تشغيل جديدة",
                    systemImage: "text.badge.plus",
                    action: onCreatePlaylist
                )
                addMenuItem(
                    "sheets:addToCollection.addFavoriteReciter",
                    en: "Add Favorite Reciter",
                    ar: "إضافة قارئ مفضّل",
                    systemImage: "star",
                    action: onAddFavoriteReciter
                )
            }
        } label: {
            BayaanExtendedIconView(.featherPlus, size: 22, color: theme.text)
                .frame(width: 44, height: 44)
                .background(theme.text.opacity(0.06), in: Circle())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .accessibilityLabel(addTitle)
        .accessibilityIdentifier("collection_tablet_add_button")
    }

    private func addMenuItem(
        _ key: String,
        en: String,
        ar: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(
                CollectionCategoryKind.tOpt(engine, key, language: language, en: en, ar: ar),
                systemImage: systemImage
            )
        }
    }

    public var body: some View {
        GeometryReader { proxy in
            let paneWidth = max(320, proxy.size.width)
            let effectiveWindowWidth = windowWidth ?? paneWidth
            let (margin, gap) = spacing(for: effectiveWindowWidth)
            let grid = gridLayout(paneWidth: paneWidth, margin: margin, gap: gap)
            let playlistCardSize = shelfCardWidth(paneWidth: paneWidth, margin: margin, gap: gap)
            let rows = chunkedCategories(columns: grid.columns)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // Header row: 28pt Bold + 44x44 circular '+' button
                    HStack(alignment: .center) {
                        Text(title)
                            .font(BayaanFont.ui(size: 28, weight: .bold, language: language))
                            .foregroundStyle(theme.text)
                            .accessibilityAddTraits(.isHeader)

                        Spacer()

                        addMenu
                    }
                    .padding(.horizontal, margin)
                    .padding(.bottom, 20)

                    // 7 Tinted Category Tiles in equal-height Flexbox-stretch rows (strictly NO Highlights category)
                    VStack(alignment: .leading, spacing: gap) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                            HStack(alignment: .top, spacing: gap) {
                                ForEach(row) { category in
                                    categoryTile(category)
                                }
                                if row.count < grid.columns {
                                    ForEach(0..<(grid.columns - row.count), id: \.self) { _ in
                                        Color.clear
                                            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                                            .accessibilityHidden(true)
                                    }
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, margin)

                    // Horizontal Playlists Shelf (ONLY rendered when playlists.count > 0)
                    if !playlists.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(
                                    CollectionCategoryKind.t(
                                        engine,
                                        "common:terms.playlists",
                                        fallback: "Playlists",
                                        arFallback: "قوائم التشغيل",
                                        language: language
                                    )
                                )
                                    .font(BayaanFont.ui(size: 22, weight: .bold, language: language))
                                    .foregroundStyle(theme.text)
                                    .accessibilityAddTraits(.isHeader)

                                Spacer()

                                Button(action: onSeeAllPlaylists) {
                                    Text(
                                        CollectionCategoryKind.t(
                                            engine,
                                            "common:actions.seeAll",
                                            fallback: "See All",
                                            arFallback: "عرض الكل",
                                            language: language
                                        )
                                    )
                                        .font(BayaanFont.ui(size: 15, weight: .semibold, language: language))
                                        .foregroundStyle(theme.textSecondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("collection_tablet_playlists_see_all")
                            }
                            .padding(.horizontal, margin)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: gap) {
                                    ForEach(playlists) { playlist in
                                        CollectionPlaylistCard(
                                            name: playlist.name,
                                            itemCount: playlist.items.count,
                                            colorHex: playlist.colorHexString,
                                            cardSize: playlistCardSize,
                                            surahCountLabel: collectionSurahCountLabel(
                                                count: playlist.items.count,
                                                engine: engine
                                            )
                                        ) {
                                            onSelectPlaylist(playlist)
                                        }
                                        .accessibilityIdentifier("collection_tablet_playlist_card_\(playlist.id)")
                                    }
                                }
                                .padding(.horizontal, margin)
                            }
                        }
                        .padding(.top, 32)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("collection_tablet_playlists_shelf")
                    }
                }
                .padding(.top, 16)
                .padding(.bottom, 32)
            }
            .background(theme.background.ignoresSafeArea())
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tablet_collection_home")
    }

    private func categoryTile(_ category: CollectionCategoryKind) -> some View {
        let label = category.label(engine: engine)
        let count = categoryCounts[category] ?? 0
        let subtitle = collectionItemCountSubtitle(
            count: count,
            emptyText: category.emptyText(engine: engine),
            engine: engine
        )
        return Button {
            onSelectCategory(category)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(category.tintColor.opacity(0.16))
                        .frame(width: 44, height: 44)
                    category.iconView(size: 22, color: category.tintColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(BayaanFont.ui(size: 17, weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)

                    #if os(iOS)
                    TabletGreedySubtitleLabel(
                        text: subtitle,
                        fontSize: 13,
                        language: language,
                        color: theme.textSecondary,
                        maxLines: 2,
                        isRTL: layoutDirection == .rightToLeft
                    )
                    #else
                    Text(subtitle)
                        .font(BayaanFont.ui(size: 13, weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    #endif
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 88, maxHeight: .infinity, alignment: .leading)
            .background(
                category.tintColor.opacity(0.12),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
        }
        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.98))
        .accessibilityLabel("\(label), \(subtitle)")
        .accessibilityIdentifier(category.accessibilityId)
    }
}

#if os(iOS)
/// Renders a standard greedy left-to-right wrapping `UILabel` (`lineBreakStrategy = []`)
/// so SwiftUI `Button`'s iOS 18/26 balanced line-breaking does not prematurely split
/// subtitles like `"Create your first playlist"` into `"Create your\nfirst playlist"`.
private struct TabletGreedySubtitleLabel: UIViewRepresentable {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let text: String
    let fontSize: CGFloat
    let language: LanguageCode
    let color: Color
    let maxLines: Int
    let isRTL: Bool

    private func resolvedFont() -> UIFont {
        let custom = BayaanFont.fontName(for: language, weight: .medium)
            .flatMap { UIFont(name: $0, size: fontSize) }
        let base = custom ?? UIFont.systemFont(ofSize: fontSize, weight: .medium)
        // `.footnote` is the style `BayaanFont.ui` scales 13 pt text by.
        return UIFontMetrics(forTextStyle: .footnote).scaledFont(
            for: base,
            compatibleWith: UITraitCollection(
                preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize)
            )
        )
    }

    private func configure(_ label: UILabel) {
        label.text = text
        label.font = resolvedFont()
        label.textColor = UIColor(color)
        label.numberOfLines = maxLines
        label.lineBreakMode = .byTruncatingTail
        label.textAlignment = isRTL ? .right : .left
        label.lineBreakStrategy = []
    }

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.backgroundColor = .clear
        label.isAccessibilityElement = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.required, for: .vertical)
        configure(label)
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        configure(label)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel, context: Context) -> CGSize? {
        configure(uiView)
        let width = proposal.width ?? UIView.layoutFittingExpandedSize.width
        guard width.isFinite, width > 0 else { return nil }
        let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: fitted.height)
    }
}
#endif
