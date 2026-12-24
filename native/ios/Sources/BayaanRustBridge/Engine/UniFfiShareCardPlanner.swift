import BayaanCoreModels
import BayaanFFI
import Foundation

public typealias FfiShareCardRequest = BayaanFFI.FfiShareCardRequest

public typealias FfiShareTextMeasure = BayaanFFI.FfiShareTextMeasure

public typealias FfiShareCardPlan = BayaanFFI.FfiShareCardPlan

/// Pure-data Swift access to Rust's Share Card layout engine (`bayaan-hifz::share`).
public enum UniFfiShareCardPlanner {
    public static func planCard(_ request: BayaanFFI.FfiShareCardRequest) -> BayaanFFI.FfiShareCardPlan {
        BayaanFFI.planShareCard(request: request)
    }

    public static func wrapWords(
        advanceWidths: [Float],
        spaceWidth: Float,
        maxWidth: Float
    ) -> [BayaanFFI.FfiShareLineBreak] {
        BayaanFFI.wrapShareWords(advanceWidths: advanceWidths, spaceWidth: spaceWidth, maxWidth: maxWidth)
    }

    public static func readingThemes() -> [BayaanFFI.FfiShareReadingTheme] {
        BayaanFFI.listShareReadingThemes()
    }

    public static func starburstPathData() -> String {
        BayaanFFI.shareStarburstPathData()
    }

    public static func canvasSize(aspect: BayaanFFI.FfiShareCardAspect) -> BayaanFFI.FfiShareCanvasSize {
        BayaanFFI.shareCanvasSize(aspect: aspect)
    }

    // MARK: - M7 Share Card Studio (2-Theme Dynamic-Height 1080px) & URL/Text Sharing

    public static func planStudioCard(
        _ request: BayaanCoreModels.StudioShareCardRequestModel
    ) -> BayaanCoreModels.StudioShareCardPlanModel {
        BayaanFFI.planStudioShareCard(request: request.toFfi()).toCoreModel()
    }

    public static func studioColors(isDarkMode: Bool) -> BayaanCoreModels.StudioCardColorsModel {
        BayaanFFI.studioShareCardColors(isDarkMode: isDarkMode).toCoreModel()
    }

    public static func qcfSurahNameChar(surahNumber: UInt16) -> String? {
        BayaanFFI.studioQcfSurahNameChar(surahNumber: surahNumber)
    }

    public static func addVerseMarker(_ text: String) -> String {
        BayaanFFI.studioAddVerseMarker(text: text)
    }

    public static func reciterUrl(slug: String) -> String {
        BayaanFFI.shareReciterUrl(slug: slug)
    }

    public static func recitationUrl(
        reciterSlug: String,
        surahNum: UInt16,
        rewayahId: String? = nil,
        timestampSec: UInt64? = nil
    ) -> String {
        BayaanFFI.shareRecitationUrl(
            reciterSlug: reciterSlug,
            surahNum: surahNum,
            rewayahId: rewayahId,
            timestampSec: timestampSec
        )
    }

    public static func surahUrl(surah: UInt16, ayah: UInt16? = nil) -> String {
        BayaanFFI.shareSurahUrl(surah: surah, ayah: ayah)
    }

    public static func verseUrl(
        surah: UInt16,
        ayah: UInt16,
        isLightTheme: Bool,
        rewayah: String? = nil
    ) -> String {
        BayaanFFI.shareVerseUrl(
            surah: surah,
            ayah: ayah,
            isLightTheme: isLightTheme,
            rewayah: rewayah
        )
    }

    public static func anchorUrl(
        anchorKey: String,
        isLightTheme: Bool,
        rewayah: String? = nil
    ) -> String? {
        BayaanFFI.shareAnchorUrl(
            anchorKey: anchorKey,
            isLightTheme: isLightTheme,
            rewayah: rewayah
        )
    }

    public static func mushafUrl(page: UInt16, isLightTheme: Bool) -> String {
        BayaanFFI.shareMushafUrl(page: page, isLightTheme: isLightTheme)
    }

    public static func adhkarUrl(superId: String) -> String {
        BayaanFFI.shareAdhkarUrl(superId: superId)
    }

    public static func dhikrUrl(superId: String, dhikrId: String) -> String {
        BayaanFFI.shareDhikrUrl(superId: superId, dhikrId: dhikrId)
    }

    public static func inferContentType(url: String) -> BayaanCoreModels.ShareUrlContentTypeKind {
        BayaanFFI.shareInferContentType(url: url).toCoreModel()
    }

    public static func extractSurahId(from url: String) -> UInt16? {
        BayaanFFI.shareExtractSurahIdFromUrl(url: url)
    }

    public static func formatQuranTextCitation(
        verseRef: String,
        rewayahSlug: String? = nil,
        rewayahShortLabel: String? = nil
    ) -> String {
        BayaanFFI.shareFormatQuranTextCitation(
            verseRef: verseRef,
            rewayahSlug: rewayahSlug,
            rewayahShortLabel: rewayahShortLabel
        )
    }

    public static func formatShareAsTextMessage(
        verseTexts: [String],
        translation: String? = nil,
        verseRef: String,
        rewayahSlug: String? = nil,
        rewayahShortLabel: String? = nil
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
