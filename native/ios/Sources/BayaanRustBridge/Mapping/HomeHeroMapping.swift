import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiHeroColorTheme {
    func toCoreModel() -> BayaanCoreModels.HeroColorThemeModel {
        BayaanCoreModels.HeroColorThemeModel(
            key: key,
            bgStart: bgStart,
            bgEnd: bgEnd,
            bgLightStart: bgLightStart,
            bgLightEnd: bgLightEnd,
            accent: accent,
            accentLight: accentLight,
            accentDim: accentDim,
            accentDark: accentDark
        )
    }
}

extension BayaanFFI.FfiSurahMeshPalette {
    func toCoreModel() -> BayaanCoreModels.SurahMeshPaletteModel {
        BayaanCoreModels.SurahMeshPaletteModel(index: index, name: name, colors: colors)
    }
}
