import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - BrowseReciterCard (`develop-ref/components/browse/BrowseReciterCard.tsx` 1:1)

public struct BrowseReciterCardView: View {
    public let reciter: CatalogReciter
    public let width: CGFloat
    public let height: CGFloat
    public let showFollowAlong: Bool
    public let theme: BayaanTheme
    public let language: LanguageCode
    public let engine: (any BayaanEngineProtocol)?
    public let isTabletSquare: Bool
    public let showPlayBadge: Bool

    public init(
        reciter: CatalogReciter,
        width: CGFloat = 120,
        height: CGFloat = 140,
        showFollowAlong: Bool = false,
        theme: BayaanTheme,
        language: LanguageCode = .en,
        engine: (any BayaanEngineProtocol)? = nil,
        isTabletSquare: Bool = false,
        showPlayBadge: Bool = false
    ) {
        self.reciter = reciter
        self.width = width
        self.height = height
        self.showFollowAlong = showFollowAlong
        self.theme = theme
        self.language = language
        self.engine = engine
        self.isTabletSquare = isTabletSquare
        self.showPlayBadge = showPlayBadge
    }

    public var body: some View {
        let displayName = engine.map {
            M5Formatting.reciterDisplayName(reciter, engine: $0, language: language)
        } ?? M5Formatting.reciterDisplayName(reciter, language: language)
        let rewayatSubtitle = M5Formatting.browseReciterCardSubtitle(
            reciter,
            engine: engine,
            language: language
        )
        let radius = BayaanScale.ms(14)

        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay {
                        ReciterPortraitFillView(name: reciter.name, slug: reciter.slug, imageUrl: reciter.imageUrl)
                    }
                    .clipped()

                if showPlayBadge {
                    BayaanIconView(.play, size: 13, color: theme.background)
                        .offset(x: 1)
                        .frame(width: 32, height: 32)
                        .background(theme.text, in: Circle())
                        .padding(8)
                }
            }
            .frame(width: width)
            .frame(height: isTabletSquare ? width : nil)
            .frame(maxHeight: isTabletSquare ? width : .infinity)
            .clipped()

            VStack(alignment: .leading, spacing: isTabletSquare ? 2 : BayaanScale.ms(1)) {
                Text(displayName)
                    .font(BayaanFont.ui(
                        size: isTabletSquare ? 14 : BayaanScale.ms(11),
                        weight: .semibold,
                        language: language
                    ))
                    .tracking(BayaanTypographyRegistry.safeTracking(-0.2, for: language))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .frame(height: isTabletSquare ? 18 : BayaanScale.ms(14), alignment: .leading)
                    .offset(y: isTabletSquare ? 0 : -1)

                HStack(spacing: BayaanScale.ms(4)) {
                    Text(rewayatSubtitle)
                        .font(BayaanFont.ui(
                            size: isTabletSquare ? 12 : BayaanScale.ms(9),
                            weight: .regular,
                            language: language
                        ))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                        .frame(height: isTabletSquare ? 16 : BayaanScale.ms(12), alignment: .leading)

                    if showFollowAlong {
                        M5FollowAlongBadge(compact: true)
                    }
                }
            }
            .padding(.horizontal, isTabletSquare ? 10 : BayaanScale.ms(8))
            .padding(.vertical, isTabletSquare ? 8 : BayaanScale.ms(6))
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: isTabletSquare ? 52 : nil, alignment: .leading)
        }
        .frame(width: width, height: isTabletSquare ? (width + 52) : height, alignment: .top)
        .background(
            theme.text.opacity(0.04),
            in: RoundedRectangle(cornerRadius: radius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}
