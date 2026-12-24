import Foundation

public struct HeroColorThemeModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { key }
    public let key: String
    public let bgStart: String
    public let bgEnd: String
    public let bgLightStart: String
    public let bgLightEnd: String
    public let accent: String
    public let accentLight: String
    public let accentDim: String
    public let accentDark: String

    public init(
        key: String,
        bgStart: String,
        bgEnd: String,
        bgLightStart: String,
        bgLightEnd: String,
        accent: String,
        accentLight: String,
        accentDim: String,
        accentDark: String
    ) {
        self.key = key
        self.bgStart = bgStart
        self.bgEnd = bgEnd
        self.bgLightStart = bgLightStart
        self.bgLightEnd = bgLightEnd
        self.accent = accent
        self.accentLight = accentLight
        self.accentDim = accentDim
        self.accentDark = accentDark
    }
}

public struct SurahMeshPaletteModel: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt8 { index }
    public let index: UInt8
    public let name: String
    public let colors: [String]

    public init(index: UInt8, name: String, colors: [String]) {
        self.index = index
        self.name = name
        self.colors = colors
    }
}

public struct BrowseAllHeroCardModel: Hashable, Codable, Sendable {
    public let route: String
    public let heightPt: UInt16
    public let borderRadiusPt: UInt16
    public let variantIndex: UInt32
    public let titleI18nKey: String
    public let titleEn: String
    public let labelI18nKey: String
    public let labelEn: String
    public let theme: HeroColorThemeModel
    public let animatedColumnCount: UInt8

    public init(
        route: String,
        heightPt: UInt16,
        borderRadiusPt: UInt16,
        variantIndex: UInt32,
        titleI18nKey: String,
        titleEn: String,
        labelI18nKey: String,
        labelEn: String,
        theme: HeroColorThemeModel,
        animatedColumnCount: UInt8
    ) {
        self.route = route
        self.heightPt = heightPt
        self.borderRadiusPt = borderRadiusPt
        self.variantIndex = variantIndex
        self.titleI18nKey = titleI18nKey
        self.titleEn = titleEn
        self.labelI18nKey = labelI18nKey
        self.labelEn = labelEn
        self.theme = theme
        self.animatedColumnCount = animatedColumnCount
    }
}

public struct RandomRecitationHeroCardModel: Hashable, Codable, Sendable {
    public let heightPt: UInt16
    public let borderRadiusPt: UInt16
    public let paddingPt: UInt16
    public let backgroundDesign: String
    public let darkBaseHex: String
    public let lightBaseHex: String
    public let variantIndex: UInt32
    public let labelEn: String
    public let subtitleEn: String
    public let picksCount: UInt32

    public init(
        heightPt: UInt16,
        borderRadiusPt: UInt16,
        paddingPt: UInt16,
        backgroundDesign: String,
        darkBaseHex: String,
        lightBaseHex: String,
        variantIndex: UInt32,
        labelEn: String,
        subtitleEn: String,
        picksCount: UInt32
    ) {
        self.heightPt = heightPt
        self.borderRadiusPt = borderRadiusPt
        self.paddingPt = paddingPt
        self.backgroundDesign = backgroundDesign
        self.darkBaseHex = darkBaseHex
        self.lightBaseHex = lightBaseHex
        self.variantIndex = variantIndex
        self.labelEn = labelEn
        self.subtitleEn = subtitleEn
        self.picksCount = picksCount
    }
}

public struct AllSurahsHeroCardModel: Hashable, Codable, Sendable {
    public let route: String
    public let borderRadiusPt: UInt16
    public let paddingPt: UInt16
    public let defaultSeedId: UInt32
    public let titleI18nKey: String
    public let titleEn: String
    public let subtitleI18nKey: String
    public let subtitleEn: String
    public let gradientColors: [String]

    public init(
        route: String,
        borderRadiusPt: UInt16,
        paddingPt: UInt16,
        defaultSeedId: UInt32,
        titleI18nKey: String,
        titleEn: String,
        subtitleI18nKey: String,
        subtitleEn: String,
        gradientColors: [String]
    ) {
        self.route = route
        self.borderRadiusPt = borderRadiusPt
        self.paddingPt = paddingPt
        self.defaultSeedId = defaultSeedId
        self.titleI18nKey = titleI18nKey
        self.titleEn = titleEn
        self.subtitleI18nKey = subtitleI18nKey
        self.subtitleEn = subtitleEn
        self.gradientColors = gradientColors
    }
}

public struct ContinueReadingHeroCardModel: Hashable, Codable, Sendable {
    public let isContinueReading: Bool
    public let headerLabel: String
    public let surahId: UInt16
    public let surahName: String
    public let surahNameArabic: String
    public let translatedNameEnglish: String
    public let versesCount: UInt16
    public let revelationPlace: RevelationPlace
    public let resumePage: UInt16?
    public let route: String
    public let heightPt: UInt16
    public let borderRadiusPt: UInt16
    public let theme: HeroColorThemeModel
    public let meshPalette: SurahMeshPaletteModel

    public init(
        isContinueReading: Bool,
        headerLabel: String,
        surahId: UInt16,
        surahName: String,
        surahNameArabic: String,
        translatedNameEnglish: String,
        versesCount: UInt16,
        revelationPlace: RevelationPlace,
        resumePage: UInt16?,
        route: String,
        heightPt: UInt16,
        borderRadiusPt: UInt16,
        theme: HeroColorThemeModel,
        meshPalette: SurahMeshPaletteModel
    ) {
        self.isContinueReading = isContinueReading
        self.headerLabel = headerLabel
        self.surahId = surahId
        self.surahName = surahName
        self.surahNameArabic = surahNameArabic
        self.translatedNameEnglish = translatedNameEnglish
        self.versesCount = versesCount
        self.revelationPlace = revelationPlace
        self.resumePage = resumePage
        self.route = route
        self.heightPt = heightPt
        self.borderRadiusPt = borderRadiusPt
        self.theme = theme
        self.meshPalette = meshPalette
    }
}

public struct SavedAdhkarHeroCardModel: Hashable, Codable, Sendable {
    public let savedCount: UInt32
    public let titleEn: String
    public let subtitleEn: String
    public let route: String
    public let heightPt: UInt16
    public let borderRadiusPt: UInt16
    public let theme: HeroColorThemeModel

    public init(
        savedCount: UInt32,
        titleEn: String,
        subtitleEn: String,
        route: String,
        heightPt: UInt16,
        borderRadiusPt: UInt16,
        theme: HeroColorThemeModel
    ) {
        self.savedCount = savedCount
        self.titleEn = titleEn
        self.subtitleEn = subtitleEn
        self.route = route
        self.heightPt = heightPt
        self.borderRadiusPt = borderRadiusPt
        self.theme = theme
    }
}

public struct HomeHeroBundleModel: Hashable, Codable, Sendable {
    public let sessionSeed: Int64
    public let sharedTheme: HeroColorThemeModel
    public let browseAllHero: BrowseAllHeroCardModel
    public let randomRecitationHero: RandomRecitationHeroCardModel
    public let allSurahsHero: AllSurahsHeroCardModel
    public let continueReadingHero: ContinueReadingHeroCardModel
    public let savedAdhkarHero: SavedAdhkarHeroCardModel?

    public init(
        sessionSeed: Int64,
        sharedTheme: HeroColorThemeModel,
        browseAllHero: BrowseAllHeroCardModel,
        randomRecitationHero: RandomRecitationHeroCardModel,
        allSurahsHero: AllSurahsHeroCardModel,
        continueReadingHero: ContinueReadingHeroCardModel,
        savedAdhkarHero: SavedAdhkarHeroCardModel?
    ) {
        self.sessionSeed = sessionSeed
        self.sharedTheme = sharedTheme
        self.browseAllHero = browseAllHero
        self.randomRecitationHero = randomRecitationHero
        self.allSurahsHero = allSurahsHero
        self.continueReadingHero = continueReadingHero
        self.savedAdhkarHero = savedAdhkarHero
    }
}

public struct RandomRecitationPickModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(reciterId):\(rewayatId):\(surahId)" }
    public let reciterId: String
    public let reciterName: String
    public let rewayatId: String
    public let surahId: UInt16

    public init(reciterId: String, reciterName: String, rewayatId: String, surahId: UInt16) {
        self.reciterId = reciterId
        self.reciterName = reciterName
        self.rewayatId = rewayatId
        self.surahId = surahId
    }
}
