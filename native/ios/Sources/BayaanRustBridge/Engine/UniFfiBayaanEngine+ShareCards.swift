import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func verseShareText(
        rewayah: BayaanCoreModels.RewayahId,
        verseKey: BayaanCoreModels.VerseKey
    ) throws -> String {
        try mapError {
            try rawEngine.getVerseShareText(rewayah: rewayah.toFfi(), verseKey: verseKey.toFfi())
        }
    }

    public func studioFontFilenameForRewayah(
        rewayah: BayaanCoreModels.RewayahId,
        script: BayaanCoreModels.MushafScript?
    ) -> String {
        rawEngine.studioFontFilenameForRewayah(rewayah: rewayah.toFfi(), script: script?.toFfi())
    }

    public func planStudioShareCard(
        _ request: BayaanCoreModels.StudioShareCardRequestModel
    ) -> BayaanCoreModels.StudioShareCardPlanModel {
        BayaanFFI.planStudioShareCard(request: request.toFfi()).toCoreModel()
    }

    public func planStudioShareCardForRewayah(
        rewayah: BayaanCoreModels.RewayahId,
        request: BayaanCoreModels.StudioShareCardRequestModel
    ) -> BayaanCoreModels.StudioShareCardPlanModel {
        rawEngine.planStudioShareCardForRewayah(
            rewayah: rewayah.toFfi(),
            request: request.toFfi()
        ).toCoreModel()
    }

    public func studioShareCardColors(isDarkMode: Bool) -> BayaanCoreModels.StudioCardColorsModel {
        BayaanFFI.studioShareCardColors(isDarkMode: isDarkMode).toCoreModel()
    }

    public func studioQcfSurahNameChar(surahNumber: UInt16) -> String? {
        BayaanFFI.studioQcfSurahNameChar(surahNumber: surahNumber)
    }

    public func studioAddVerseMarker(_ text: String) -> String {
        BayaanFFI.studioAddVerseMarker(text: text)
    }

    public func shareStarburstPathData() -> String {
        BayaanFFI.shareStarburstPathData()
    }

    public func shareReciterUrl(slug: String) -> String {
        BayaanFFI.shareReciterUrl(slug: slug)
    }

    public func shareRecitationUrl(
        reciterSlug: String,
        surahNum: UInt16,
        rewayahId: String?,
        timestampSec: UInt64?
    ) -> String {
        BayaanFFI.shareRecitationUrl(
            reciterSlug: reciterSlug,
            surahNum: surahNum,
            rewayahId: rewayahId,
            timestampSec: timestampSec
        )
    }

    public func shareSurahUrl(surah: UInt16, ayah: UInt16?) -> String {
        BayaanFFI.shareSurahUrl(surah: surah, ayah: ayah)
    }

    public func shareVerseUrl(
        surah: UInt16,
        ayah: UInt16,
        isLightTheme: Bool,
        rewayah: String?
    ) -> String {
        BayaanFFI.shareVerseUrl(
            surah: surah,
            ayah: ayah,
            isLightTheme: isLightTheme,
            rewayah: rewayah
        )
    }

    public func shareAnchorUrl(
        anchorKey: String,
        isLightTheme: Bool,
        rewayah: String?
    ) -> String? {
        BayaanFFI.shareAnchorUrl(
            anchorKey: anchorKey,
            isLightTheme: isLightTheme,
            rewayah: rewayah
        )
    }

    public func shareMushafUrl(page: UInt16, isLightTheme: Bool) -> String {
        BayaanFFI.shareMushafUrl(page: page, isLightTheme: isLightTheme)
    }

    public func shareAdhkarUrl(superId: String) -> String {
        BayaanFFI.shareAdhkarUrl(superId: superId)
    }

    public func shareDhikrUrl(superId: String, dhikrId: String) -> String {
        BayaanFFI.shareDhikrUrl(superId: superId, dhikrId: dhikrId)
    }

    public func shareInferContentType(url: String) -> BayaanCoreModels.ShareUrlContentTypeKind {
        BayaanFFI.shareInferContentType(url: url).toCoreModel()
    }

    public func shareExtractSurahIdFromUrl(_ url: String) -> UInt16? {
        BayaanFFI.shareExtractSurahIdFromUrl(url: url)
    }

    public func shareFormatQuranTextCitation(
        verseRef: String,
        rewayahSlug: String?,
        rewayahShortLabel: String?
    ) -> String {
        BayaanFFI.shareFormatQuranTextCitation(
            verseRef: verseRef,
            rewayahSlug: rewayahSlug,
            rewayahShortLabel: rewayahShortLabel
        )
    }

    public func shareFormatAsTextMessage(
        verseTexts: [String],
        translation: String?,
        verseRef: String,
        rewayahSlug: String?,
        rewayahShortLabel: String?
    ) -> String {
        BayaanFFI.shareFormatAsTextMessage(
            verseTexts: verseTexts,
            translation: translation,
            verseRef: verseRef,
            rewayahSlug: rewayahSlug,
            rewayahShortLabel: rewayahShortLabel
        )
    }
}
