import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import CoreGraphics
import Foundation
import ImageIO
import XCTest

final class ShareCardRenderingTests: XCTestCase {
    private let pngMagicHeader: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    // 6. Live Rust planShareCard + CoreGraphics PNG Renderer across aspects & 14 themes
    func testLiveRustPlanShareCardRendersRealPngBytesAcrossAspectsAndThemes() throws {
        let rustPlanner = TestLiveRustShareCardPlanner()
        XCTAssertEqual(rustPlanner.readingThemes().count, 14)

        let svgPath = ShareCardRenderer.parseSVGPath(rustPlanner.starburstPathData())
        XCTAssertNotNil(svgPath)
        XCTAssertFalse(svgPath?.boundingBox.isEmpty ?? true)

        let renderer = ShareCardRenderer(planner: rustPlanner)
        let content = ShareCardContent(
            surahNumber: 2,
            surahName: "Al-Baqarah",
            ayahStart: 255,
            ayahEnd: 255,
            arabicText: "ٱللَّهُ لَا إِلَٰهَ إِلَّا هُوَ ٱلْحَىُّ ٱلْقَيُّومُ",
            translations: [
                ShareTranslation(text: "Allah - there is no deity except Him, the Ever-Living, the Sustainer of all existence.")
            ],
            basmallahText: "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ"
        )

        for aspect in ShareAspect.allCases {
            let result = renderer.renderPlanAndPNG(
                content: content,
                options: ShareCardOptions(aspect: aspect, theme: .classic(mode: .dark))
            )
            let unwrapped = try XCTUnwrap(result)
            XCTAssertEqual(Array(unwrapped.pngData.prefix(8)), pngMagicHeader)
            XCTAssertEqual(unwrapped.plan.width, aspect.width)
            XCTAssertEqual(unwrapped.plan.height, aspect.height)

            let imageSource = try XCTUnwrap(CGImageSourceCreateWithData(unwrapped.pngData as CFData, nil))
            let cgImage = try XCTUnwrap(CGImageSourceCreateImageAtIndex(imageSource, 0, nil))
            XCTAssertEqual(cgImage.width, aspect.width)
            XCTAssertEqual(cgImage.height, aspect.height)
        }

        for theme in rustPlanner.readingThemes() {
            let png = renderer.renderPNGData(
                content: content,
                options: ShareCardOptions(aspect: .square1x1, theme: .reading(themeId: theme.id), outputScale: 0.25)
            )
            let data = try XCTUnwrap(png)
            XCTAssertEqual(Array(data.prefix(8)), pngMagicHeader)
        }

        for preset in ShareThemes.gradientPresets {
            let png = renderer.renderPNGData(
                content: content,
                options: ShareCardOptions(aspect: .story9x16, theme: preset.theme, outputScale: 0.25)
            )
            let data = try XCTUnwrap(png)
            XCTAssertEqual(Array(data.prefix(8)), pngMagicHeader)
        }
    }
}
