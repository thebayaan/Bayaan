import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import SwiftUI
import XCTest

final class DesignTokenTests: XCTestCase {
    // MARK: - 1. 14 Reading Themes & Positional Pairs

    func testAllFourteenReadingThemesAndPositionalPairs() {
        XCTAssertEqual(BayaanReadingThemeID.allCases.count, 14)
        XCTAssertEqual(BayaanReadingThemeID.lightThemes.count, 7)
        XCTAssertEqual(BayaanReadingThemeID.darkThemes.count, 7)

        // Positional pairs: Cream<->Navy, Parchment<->Sepia, White<->Black, Sage<->Sage, Rose<->Charcoal, Cool<->Indigo, Sand<->Amber
        for (light, dark) in zip(BayaanReadingThemeID.lightThemes, BayaanReadingThemeID.darkThemes) {
            XCTAssertFalse(light.isDark)
            XCTAssertTrue(dark.isDark)
            XCTAssertEqual(light.pairedCounterpart, dark)
            XCTAssertEqual(dark.pairedCounterpart, light)
        }

        let cream = BayaanTheme(readingThemeID: .default)
        XCTAssertEqual(cream.backgroundRGBA.hexString, "#F4F3EC")
        XCTAssertEqual(cream.backgroundSecondaryRGBA.hexString, "#EDEBE3")
        XCTAssertEqual(cream.textRGBA.hexString, "#06151C")
        XCTAssertEqual(cream.textSecondaryRGBA.hexString, "#052C39")
        XCTAssertEqual(cream.groupedCardRGBA.hexString, "#FFFFFF")

        let navy = BayaanTheme(readingThemeID: .darkDefault)
        XCTAssertEqual(navy.backgroundRGBA.hexString, "#050B10")
        XCTAssertEqual(navy.backgroundSecondaryRGBA.hexString, "#06151C")
        XCTAssertEqual(navy.textRGBA.hexString, "#FFFFFF")
        XCTAssertEqual(navy.textSecondaryRGBA.hexString, "#B0B0B0")
        XCTAssertEqual(navy.groupedCardRGBA.a, 0.07, accuracy: 0.001)
    }

    // MARK: - 2. 18 Primary Accents & WCAG readableAccent

    func testAllEighteenAccentsAndWcagReadableAccent() {
        XCTAssertEqual(BayaanPrimaryAccent.allCases.count, 18)
        // Canonical origin/develop default accent (`develop-ref/store/themeStore.ts:71`: `primaryColor: 'Blue'`).
        XCTAssertEqual(BayaanPrimaryAccent.default, .blue)
        XCTAssertEqual(BayaanPrimaryAccent.blue.hex, "#2196F3")
        XCTAssertEqual(BayaanPrimaryAccent.green.hex, "#4CAF50")

        // Low-contrast accents (Amber/Lime on Cream light; Purple/Indigo on Navy dark) MUST adjust to >= 4.5:1 for text
        for themeID in BayaanReadingThemeID.allCases {
            for accent in BayaanPrimaryAccent.allCases {
                let theme = BayaanTheme(readingThemeID: themeID, primaryAccent: accent)
                let textAccent = theme.readableAccentRGBA(contrast: BayaanTheme.textContrastMinimum)
                XCTAssertGreaterThanOrEqual(
                    textAccent.contrastRatio(against: theme.backgroundRGBA),
                    BayaanTheme.textContrastMinimum - 0.01,
                    "Text accent contrast failed for \(themeID) + \(accent)"
                )

                let iconAccent = theme.readableAccentRGBA(contrast: BayaanTheme.iconContrastMinimum)
                XCTAssertGreaterThanOrEqual(
                    iconAccent.contrastRatio(against: theme.backgroundRGBA),
                    BayaanTheme.iconContrastMinimum - 0.01,
                    "Icon accent contrast failed for \(themeID) + \(accent)"
                )
            }
        }
    }

    // MARK: - 3. Typography & 0pt Script Guardrail

    func testTypographyScriptLetterSpacingGuardrail() {
        XCTAssertEqual(BayaanCoreModels.LanguageCode.allCases.count, 20)

        let zeroTrackingLanguages: [BayaanCoreModels.LanguageCode] = [.ar, .ur, .fa, .bn, .hi, .ml, .ta]
        for lang in zeroTrackingLanguages {
            let spec = BayaanTypographyRegistry.spec(for: lang)
            XCTAssertFalse(spec.allowsLetterSpacing, "\(lang) must disallow non-zero letter spacing")
            XCTAssertEqual(BayaanTypographyRegistry.safeTracking(1.2, for: lang), 0)
            XCTAssertEqual(BayaanTypographyRegistry.safeTracking(-0.8, for: lang), 0)
        }

        XCTAssertEqual(BayaanTypographyRegistry.safeTracking(0, forScript: .thaa), 0)
        XCTAssertEqual(BayaanTypographyRegistry.safeTracking(1.2, for: .en), 1.2)
        XCTAssertEqual(BayaanTypographyRegistry.safeTracking(1.2, for: .ru), 1.2)
        XCTAssertEqual(BayaanFont.fontName(for: .en, weight: .bold), "Manrope-Bold")
        XCTAssertEqual(BayaanFont.fontName(for: .ar, weight: .semibold), "IBMPlexSansArabic-SemiBold")
        XCTAssertNil(BayaanFont.fontName(for: .bn, weight: .regular))
    }

    // MARK: - 4. Semantic Tokens (26 Tajweed, 4 Allah, 5 Highlights, Bookmark Teal, 24pt Metrics)

    func testSemanticTokensTajweedAllahHighlightsAndLayoutMetrics() {
        XCTAssertEqual(BayaanTajweedRule.allCases.count, 26)
        XCTAssertEqual(BayaanTajweedRule.maddaNecessary.lightHex, "#BF0100")
        XCTAssertEqual(BayaanTajweedRule.silah.lightHex, "#8A4FFF")
        XCTAssertEqual(BayaanTajweedColors.rewayahDiffBackgroundRGBA.a, 0.30, accuracy: 0.001)

        // Dark mode increases lightness relative to light mode
        let lightGhunnah = BayaanTajweedRule.ghunnah.rgba(isDark: false)
        let darkGhunnah = BayaanTajweedRule.ghunnah.rgba(isDark: true)
        XCTAssertGreaterThan(darkGhunnah.relativeLuminance, lightGhunnah.relativeLuminance)

        XCTAssertEqual(BayaanAllahHighlightPalette.allCases.count, 4)
        XCTAssertEqual(BayaanAllahHighlightPalette.gold.lightHex, "#A86A00")
        XCTAssertEqual(BayaanAllahHighlightPalette.gold.darkHex, "#F6C453")

        XCTAssertEqual(BayaanHighlightSwatch.allCases.count, 5)
        for swatch in BayaanHighlightSwatch.allCases {
            XCTAssertEqual(swatch.rgba.a, 0.30, accuracy: 0.001)
        }

        XCTAssertEqual(Int((BayaanVerseAnnotationTokens.bookmarkHighlightRGBA.r * 255).rounded()), 64)
        XCTAssertEqual(Int((BayaanVerseAnnotationTokens.bookmarkHighlightRGBA.g * 255).rounded()), 190)
        XCTAssertEqual(Int((BayaanVerseAnnotationTokens.bookmarkHighlightRGBA.b * 255).rounded()), 190)
        XCTAssertEqual(BayaanVerseAnnotationTokens.bookmarkHighlightRGBA.a, 0.34, accuracy: 0.001)

        XCTAssertEqual(BayaanLayoutMetrics.groupedCardRadius, 24)
        XCTAssertEqual(BayaanLayoutMetrics.tabBarHeight, 55)
        XCTAssertEqual(BayaanLayoutMetrics.miniPlayerHeight, 50)
        XCTAssertEqual(BayaanLayoutMetrics.miniPlayerAvatarSize, 36)
        XCTAssertEqual(BayaanLayoutMetrics.miniPlayerAvatarInset, 7)
    }

    // MARK: - 5. All 46 Custom Bayaan SVG Icons

    func testAllFortySixCustomBayaanIconsParseCleanly() {
        XCTAssertEqual(BayaanIcon.allCases.count, 46)
        XCTAssertEqual(BayaanIcon.iconsWithFilledVariant.count, 11)

        for icon in BayaanIcon.allCases {
            let outlinePaths = icon.resolvedPaths(filled: false)
            XCTAssertFalse(outlinePaths.isEmpty, "\(icon) outline must have layers")
            for (_, path) in outlinePaths {
                XCTAssertFalse(path.isEmpty, "\(icon) outline layer produced empty path")
            }

            let filledPaths = icon.resolvedPaths(filled: true)
            XCTAssertFalse(filledPaths.isEmpty, "\(icon) filled must have layers")
            for (_, path) in filledPaths {
                XCTAssertFalse(path.isEmpty, "\(icon) filled layer produced empty path")
            }
        }

        let starburst = BayaanStarburstLogoShape().path(in: CGRect(x: 0, y: 0, width: 100, height: 85))
        XCTAssertFalse(starburst.isEmpty)
    }

    // MARK: - 6. SurahGradientMesh Palettes

    func testSurahGradientMeshPalettesAreDeterministic() {
        XCTAssertEqual(SurahMeshPalettes.all.count, 6)
        XCTAssertEqual(SurahMeshPalettes.palette(forSurah: 1), SurahMeshPalettes.all[0])
        XCTAssertEqual(SurahMeshPalettes.palette(forSurah: 7), SurahMeshPalettes.all[0])
        XCTAssertEqual(
            SurahMeshPalettes.palette(forKey: "warsh"),
            SurahMeshPalettes.palette(forKey: "warsh")
        )
    }

    // MARK: - 7. Rust-Driven Rich Home Feed & Situational Rules (M6 MAJOR-1)

    func testRustRichHomeFeedSituationalRules() throws {
        let engine = PreviewBayaanEngine()
        let fridayMorning = LocalTimeContext(
            nowUnixMs: 1_775_809_800_000,
            localYmd: "2026-04-10",
            localHour: 9,
            localWeekday: 6,
            tzOffsetMinutes: 0
        )
        let feed = try engine.buildRichHomeFeed(
            time: fridayMorning,
            options: HomeFeedOptionsModel(sessionSeed: 1, recitersViewOpenCount: 0)
        )
        XCTAssertNotNil(feed.situational)
    }
}
