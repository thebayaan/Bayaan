import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func verseShareText(rewayah: RewayahId, verseKey: VerseKey) throws -> String {
        try verseArabicText(rewayah: rewayah, verseKey: verseKey)
    }

    public func studioFontFilenameForRewayah(rewayah: RewayahId, script: MushafScript?) -> String {
        switch script {
        case .madani1405:
            return "DigitalKhattQuranicV1.otf"
        case .indoPak where rewayah == .hafs:
            return "DigitalKhattIndoPak.otf"
        default:
            return "DigitalKhattFont.otf"
        }
    }

    public func planStudioShareCard(_ request: StudioShareCardRequestModel) -> StudioShareCardPlanModel {
        let colors = studioShareCardColors(isDarkMode: request.isDarkMode)
        return StudioShareCardPlanModel(
            width: request.canvasWidth,
            totalHeight: 600,
            padding: 60,
            contentWidth: max(0, request.canvasWidth - 120),
            scale: request.canvasWidth / 1080.0,
            isDarkMode: request.isDarkMode,
            colors: colors,
            sections: [],
            rewayahLabel: nil,
            watermark: nil
        )
    }

    public func planStudioShareCardForRewayah(
        rewayah: RewayahId,
        request: StudioShareCardRequestModel
    ) -> StudioShareCardPlanModel {
        planStudioShareCard(request)
    }

    public func studioShareCardColors(isDarkMode: Bool) -> StudioCardColorsModel {
        if isDarkMode {
            return StudioCardColorsModel(
                mode: .dark,
                isDarkMode: true,
                background: 0xFF05_0B10,
                text: 0xFFE8_E8E8,
                secondary: 0xFFB0_B0B0,
                divider: 0xFFB0_B0B0,
                backgroundHex: "#050b10",
                textHex: "#e8e8e8",
                secondaryHex: "#B0B0B0",
                dividerHex: "#B0B0B0"
            )
        }
        return StudioCardColorsModel(
            mode: .light,
            isDarkMode: false,
            background: 0xFFF4_F3EC,
            text: 0xFF06_151C,
            secondary: 0xFF05_2C39,
            divider: 0xFF05_2C39,
            backgroundHex: "#f4f3ec",
            textHex: "#06151C",
            secondaryHex: "#052c39",
            dividerHex: "#052c39"
        )
    }

    public func studioQcfSurahNameChar(surahNumber: UInt16) -> String? { nil }

    public func studioAddVerseMarker(_ text: String) -> String { text }

    public func shareStarburstPathData() -> String { "" }

    public func shareReciterUrl(slug: String) -> String { "https://app.thebayaan.com/reciter/\(slug)" }

    public func shareRecitationUrl(
        reciterSlug: String,
        surahNum: UInt16,
        rewayahId: String?,
        timestampSec: UInt64?
    ) -> String { "https://app.thebayaan.com/reciter/\(reciterSlug)/\(surahNum)" }

    public func shareSurahUrl(surah: UInt16, ayah: UInt16?) -> String {
        ayah.map { "https://app.thebayaan.com/quran/\(surah)?v=\($0)" } ?? "https://app.thebayaan.com/quran/\(surah)"
    }

    public func shareVerseUrl(surah: UInt16, ayah: UInt16, isLightTheme: Bool, rewayah: String?) -> String {
        "https://app.thebayaan.com/quran/\(surah)/\(ayah)"
    }

    public func shareAnchorUrl(anchorKey: String, isLightTheme: Bool, rewayah: String?) -> String? { nil }

    public func shareMushafUrl(page: UInt16, isLightTheme: Bool) -> String {
        isLightTheme ? "https://app.thebayaan.com/mushaf/\(page)?theme=light" : "https://app.thebayaan.com/mushaf/\(page)"
    }

    public func shareAdhkarUrl(superId: String) -> String { "https://app.thebayaan.com/adhkar/\(superId)" }

    public func shareDhikrUrl(superId: String, dhikrId: String) -> String { "https://app.thebayaan.com/adhkar/\(superId)/\(dhikrId)" }

    public func shareInferContentType(url: String) -> ShareUrlContentTypeKind { .surah }

    public func shareExtractSurahIdFromUrl(_ url: String) -> UInt16? { nil }

    public func shareFormatQuranTextCitation(
        verseRef: String,
        rewayahSlug: String?,
        rewayahShortLabel: String?
    ) -> String { "Quran \(verseRef)" }

    public func shareFormatAsTextMessage(
        verseTexts: [String],
        translation: String?,
        verseRef: String,
        rewayahSlug: String?,
        rewayahShortLabel: String?
    ) -> String {
        (verseTexts + (translation.map { [$0] } ?? []) + ["-- Quran \(verseRef)"]).joined(separator: "\n\n")
    }
}
#endif
