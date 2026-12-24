import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - 2. RandomRecitationHero (`components/hero/RandomRecitationHero.tsx` + `FWRibbonBackground` 1:1)

/// Exact `fw-ribbon` Bezier ribbon card (`75pt` compact on phone, fills 150pt on iPad 2:1 row).
public struct HomeRandomRecitationHeroView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let model: RandomRecitationHeroCardModel
    public let fillHeight: Bool
    public let engine: (any BayaanEngineProtocol)?
    public let localizedLabel: String?
    public let localizedSubtitle: String?
    public let onPress: () -> Void

    public init(
        model: RandomRecitationHeroCardModel,
        fillHeight: Bool = false,
        engine: (any BayaanEngineProtocol)? = nil,
        localizedLabel: String? = nil,
        localizedSubtitle: String? = nil,
        onPress: @escaping () -> Void
    ) {
        self.model = model
        self.fillHeight = fillHeight
        self.engine = engine
        self.localizedLabel = localizedLabel
        self.localizedSubtitle = localizedSubtitle
        self.onPress = onPress
    }

    private static let randomVariants: [(labelKey: String, subtitleKey: String, labelAr: String, subtitleAr: String)] = [
        ("home:randomHero.shuffleListen", "home:randomHero.letQuranSurprise", "استمع عشوائيًا", "دع القرآن يفاجئك"),
        ("home:randomHero.discover", "home:randomHero.hearSomethingNew", "اكتشف", "استمع إلى شيء جديد"),
        ("home:randomHero.explore", "home:randomHero.discoverNewVoice", "استكشف", "اكتشف صوتًا جديدًا"),
        ("home:randomHero.randomRecitation", "home:randomHero.surpriseMe", "تلاوة عشوائية", "فاجئني"),
        ("home:randomHero.shuffleListen", "home:randomHero.exploreUnexpected", "استمع عشوائيًا", "استكشف غير المتوقع"),
        ("home:randomHero.randomMix", "home:randomHero.chosenForMoment", "مزيج عشوائي", "تلاوة اختيرت لهذه اللحظة"),
    ]

    public var body: some View {
        let isDark = theme.isDarkMode
        let baseBg = Color(bayaanHex: isDark ? model.darkBaseHex : model.lightBaseHex)
        let labelColor = isDark ? Color.white.opacity(0.50) : Color.black.opacity(0.45)
        let subtitleColor = isDark ? Color.white : Color(bayaanHex: "#1a1a2e")
        let radius = BayaanScale.ms(CGFloat(model.borderRadiusPt > 0 ? model.borderRadiusPt : 20))
        let padding = BayaanScale.ms(CGFloat(model.paddingPt > 0 ? model.paddingPt : 14))
        let compactHeight = BayaanScale.ms(CGFloat(model.heightPt > 0 ? model.heightPt : 75))
        let variant = Self.randomVariants[Int(model.variantIndex) % Self.randomVariants.count]
        let resolvedLabel = localizedLabel ?? BayaanLocalizedText.t(
            engine,
            variant.labelKey,
            language: language,
            en: model.labelEn,
            ar: variant.labelAr
        )
        let labelText = language.isRTL ? resolvedLabel : resolvedLabel.uppercased()
        let subtitleText = localizedSubtitle ?? BayaanLocalizedText.t(
            engine,
            variant.subtitleKey,
            language: language,
            en: model.subtitleEn,
            ar: variant.subtitleAr
        )

        Button {
            #if os(iOS)
            BayaanHaptics.impact(.medium)
            #endif
            onPress()
        } label: {
            ZStack(alignment: .leading) {
                baseBg
                FWRibbonBackgroundCanvas(isDark: isDark)
                    .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: BayaanScale.vs(2)) {
                    Text(labelText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(9), weight: .bold, language: language))
                        .tracking(BayaanTypographyRegistry.safeTracking(BayaanScale.ms(0.5), for: language))
                        .foregroundStyle(labelColor)
                        .lineLimit(1)

                    Text(subtitleText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                        .foregroundStyle(subtitleColor)
                        .lineLimit(2)
                }
                .padding(padding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
            .frame(height: fillHeight ? nil : compactHeight)
            .frame(maxHeight: fillHeight ? .infinity : nil)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
        .buttonStyle(BayaanHomeHeroPressStyle(scaleTo: 0.98))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(labelText), \(subtitleText)")
        .accessibilityIdentifier("home_random_recitation_hero")
    }
}

/// Exact 3-curve rainbow ribbon SVG (`components/hero/random-recitation/backgrounds.tsx:446-538`).
public struct FWRibbonBackgroundCanvas: View {
    public let isDark: Bool

    public init(isDark: Bool) {
        self.isDark = isDark
    }

    public var body: some View {
        Canvas { ctx, size in
            let sx = size.width / 400.0
            let sy = size.height / 85.0
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * sx, y: y * sy)
            }

            let rib1Stops: [Gradient.Stop] = [
                .init(color: Color(bayaanHex: "#8b5cf6").opacity(isDark ? 0.40 : 0.20), location: 0.00),
                .init(color: Color(bayaanHex: "#ec4899").opacity(isDark ? 0.35 : 0.15), location: 0.25),
                .init(color: Color(bayaanHex: "#38bdf8").opacity(isDark ? 0.30 : 0.15), location: 0.50),
                .init(color: Color(bayaanHex: "#34d399").opacity(isDark ? 0.35 : 0.15), location: 0.75),
                .init(color: Color(bayaanHex: "#fbbf24").opacity(isDark ? 0.30 : 0.15), location: 1.00),
            ]
            let rib2Stops: [Gradient.Stop] = [
                .init(color: Color(bayaanHex: "#34d399").opacity(isDark ? 0.20 : 0.10), location: 0.00),
                .init(color: Color(bayaanHex: "#8b5cf6").opacity(isDark ? 0.25 : 0.12), location: 0.50),
                .init(color: Color(bayaanHex: "#ec4899").opacity(isDark ? 0.20 : 0.10), location: 1.00),
            ]

            let rib1 = GraphicsContext.Shading.linearGradient(
                Gradient(stops: rib1Stops),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: size.width, y: 0)
            )
            let rib2 = GraphicsContext.Shading.linearGradient(
                Gradient(stops: rib2Stops),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: size.width, y: 0)
            )

            // Path 1: M0 55 Q50 20, 100 40 T200 35 T300 50 T400 30
            var p1 = Path()
            p1.move(to: pt(0, 55))
            p1.addQuadCurve(to: pt(100, 40), control: pt(50, 20))
            p1.addQuadCurve(to: pt(200, 35), control: pt(150, 60))
            p1.addQuadCurve(to: pt(300, 50), control: pt(250, 10))
            p1.addQuadCurve(to: pt(400, 30), control: pt(350, 90))
            ctx.drawLayer { layer in
                layer.opacity = 0.8
                layer.stroke(p1, with: rib1, style: StrokeStyle(lineWidth: 3.0 * min(sx, sy), lineCap: .round))
            }

            // Path 2: M0 65 Q80 30, 150 50 T280 45 T400 60
            var p2 = Path()
            p2.move(to: pt(0, 65))
            p2.addQuadCurve(to: pt(150, 50), control: pt(80, 30))
            p2.addQuadCurve(to: pt(280, 45), control: pt(220, 70))
            p2.addQuadCurve(to: pt(400, 60), control: pt(340, 20))
            ctx.drawLayer { layer in
                layer.opacity = 0.6
                layer.stroke(p2, with: rib2, style: StrokeStyle(lineWidth: 2.0 * min(sx, sy), lineCap: .round))
            }

            // Path 3: M0 45 Q60 70, 120 45 T240 55 T360 40 T400 50
            var p3 = Path()
            p3.move(to: pt(0, 45))
            p3.addQuadCurve(to: pt(120, 45), control: pt(60, 70))
            p3.addQuadCurve(to: pt(240, 55), control: pt(180, 20))
            p3.addQuadCurve(to: pt(360, 40), control: pt(300, 90))
            p3.addQuadCurve(to: pt(400, 50), control: pt(420, -10))
            ctx.drawLayer { layer in
                layer.opacity = 0.3
                layer.stroke(p3, with: rib1, style: StrokeStyle(lineWidth: 1.5 * min(sx, sy), lineCap: .round))
            }
        }
    }
}

// MARK: - 3. Unified HeroSection (`components/hero/HeroSection.tsx` + `RecitersHero.tsx` 1:1)

/// Phone: stacked BrowseAllHero (150pt) + vs(10) gap + RandomRecitationHero (75pt).
/// iPad: 2:1 horizontal row at BrowseAllHero height (150pt).
public struct HomeHeroSectionView: View {
    public let heroBundle: HomeHeroBundleModel
    public let isTablet: Bool
    public let paneWidth: CGFloat
    public let isScreenActive: Bool
    public let engine: (any BayaanEngineProtocol)?
    public let browseLabel: String?
    public let browseTitle: String?
    public let randomLabel: String?
    public let randomSubtitle: String?
    public let browseZoomSourceID: String?
    public let onBrowseAllReciters: () -> Void
    public let onRandomRecitation: () -> Void

    public init(
        heroBundle: HomeHeroBundleModel,
        isTablet: Bool,
        paneWidth: CGFloat,
        isScreenActive: Bool = true,
        engine: (any BayaanEngineProtocol)? = nil,
        browseLabel: String? = nil,
        browseTitle: String? = nil,
        randomLabel: String? = nil,
        randomSubtitle: String? = nil,
        browseZoomSourceID: String? = nil,
        onBrowseAllReciters: @escaping () -> Void,
        onRandomRecitation: @escaping () -> Void
    ) {
        self.heroBundle = heroBundle
        self.isTablet = isTablet
        self.paneWidth = paneWidth
        self.isScreenActive = isScreenActive
        self.engine = engine
        self.browseLabel = browseLabel
        self.browseTitle = browseTitle
        self.randomLabel = randomLabel
        self.randomSubtitle = randomSubtitle
        self.browseZoomSourceID = browseZoomSourceID
        self.onBrowseAllReciters = onBrowseAllReciters
        self.onRandomRecitation = onRandomRecitation
    }

    public var body: some View {
        // The same edge as the shelf titles and cards below (`RecitersHero.tsx`, `HeroSection.tsx`).
        let pad = BayaanScale.ms(16)
        let heroHeight = BayaanScale.ms(CGFloat(heroBundle.browseAllHero.heightPt > 0 ? heroBundle.browseAllHero.heightPt : 150))

        Group {
            if isTablet {
                let innerWidth = max(0, paneWidth - pad * 3)
                let mainWidth = innerWidth * (2.0 / 3.0)
                let randomWidth = innerWidth * (1.0 / 3.0)
                HStack(spacing: pad) {
                    HomeBrowseAllHeroView(
                        model: heroBundle.browseAllHero,
                        sessionSeed: heroBundle.sessionSeed,
                        isScreenActive: isScreenActive,
                        engine: engine,
                        localizedLabel: browseLabel,
                        localizedTitle: browseTitle,
                        zoomSourceID: browseZoomSourceID,
                        onPress: onBrowseAllReciters
                    )
                    .frame(width: mainWidth, height: heroHeight)

                    HomeRandomRecitationHeroView(
                        model: heroBundle.randomRecitationHero,
                        fillHeight: true,
                        engine: engine,
                        localizedLabel: randomLabel,
                        localizedSubtitle: randomSubtitle,
                        onPress: onRandomRecitation
                    )
                    .frame(width: randomWidth, height: heroHeight)
                }
                .padding(.horizontal, pad)
            } else {
                VStack(spacing: BayaanScale.vs(10)) {
                    HomeBrowseAllHeroView(
                        model: heroBundle.browseAllHero,
                        sessionSeed: heroBundle.sessionSeed,
                        isScreenActive: isScreenActive,
                        engine: engine,
                        localizedLabel: browseLabel,
                        localizedTitle: browseTitle,
                        zoomSourceID: browseZoomSourceID,
                        onPress: onBrowseAllReciters
                    )
                    .padding(.horizontal, pad)

                    HomeRandomRecitationHeroView(
                        model: heroBundle.randomRecitationHero,
                        fillHeight: false,
                        engine: engine,
                        localizedLabel: randomLabel,
                        localizedSubtitle: randomSubtitle,
                        onPress: onRandomRecitation
                    )
                    .padding(.horizontal, pad)
                }
            }
        }
        .padding(.bottom, BayaanScale.ms(16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_hero_section")
    }
}
