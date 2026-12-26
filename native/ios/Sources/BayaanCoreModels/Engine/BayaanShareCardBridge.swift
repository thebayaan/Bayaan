import Foundation

/// Share card layout and shared links and text.
public protocol BayaanShareCardBridge: AnyObject, Sendable {
    func verseShareText(rewayah: RewayahId, verseKey: VerseKey) throws -> String

    func studioFontFilenameForRewayah(rewayah: RewayahId, script: MushafScript?) -> String

    func planStudioShareCard(_ request: StudioShareCardRequestModel) -> StudioShareCardPlanModel

    func planStudioShareCardForRewayah(
        rewayah: RewayahId,
        request: StudioShareCardRequestModel
    ) -> StudioShareCardPlanModel

    func studioShareCardColors(isDarkMode: Bool) -> StudioCardColorsModel

    func studioQcfSurahNameChar(surahNumber: UInt16) -> String?

    func studioAddVerseMarker(_ text: String) -> String

    func shareStarburstPathData() -> String

    func shareReciterUrl(slug: String) -> String

    func shareRecitationUrl(
        reciterSlug: String,
        surahNum: UInt16,
        rewayahId: String?,
        timestampSec: UInt64?
    ) -> String

    func shareSurahUrl(surah: UInt16, ayah: UInt16?) -> String

    func shareVerseUrl(
        surah: UInt16,
        ayah: UInt16,
        isLightTheme: Bool,
        rewayah: String?
    ) -> String

    func shareAnchorUrl(
        anchorKey: String,
        isLightTheme: Bool,
        rewayah: String?
    ) -> String?

    func shareMushafUrl(page: UInt16, isLightTheme: Bool) -> String

    func shareAdhkarUrl(superId: String) -> String

    func shareDhikrUrl(superId: String, dhikrId: String) -> String

    func shareInferContentType(url: String) -> ShareUrlContentTypeKind

    func shareExtractSurahIdFromUrl(_ url: String) -> UInt16?

    func shareFormatQuranTextCitation(
        verseRef: String,
        rewayahSlug: String?,
        rewayahShortLabel: String?
    ) -> String

    func shareFormatAsTextMessage(
        verseTexts: [String],
        translation: String?,
        verseRef: String,
        rewayahSlug: String?,
        rewayahShortLabel: String?
    ) -> String
}
