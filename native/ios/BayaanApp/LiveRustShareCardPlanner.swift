import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import Foundation

// MARK: - Live Rust Share Card Planner

/// Live production Share Card planner calling Rust `UniFfiShareCardPlanner`
/// (`planShareCard`, `wrapShareWords`, `listShareReadingThemes`, `shareStarburstPathData`).
public struct LiveRustShareCardPlanner: ShareCardPlanning {
    public init() {}

    public func readingThemes() -> [ShareReadingTheme] {
        UniFfiShareCardPlanner.readingThemes().map { t in
            ShareReadingTheme(
                id: t.id,
                name: t.name,
                mode: t.mode == .dark ? .dark : .light,
                backgroundARGB: t.background,
                backgroundSecondaryARGB: t.backgroundSecondary,
                textARGB: t.text,
                textSecondaryARGB: t.textSecondary,
                cardARGB: t.card
            )
        }
    }

    public func starburstPathData() -> String {
        UniFfiShareCardPlanner.starburstPathData()
    }

    public func wrapWords(advanceWidths: [Float], spaceWidth: Float, maxWidth: Float) -> [ShareLineBreak] {
        UniFfiShareCardPlanner.wrapWords(
            advanceWidths: advanceWidths,
            spaceWidth: spaceWidth,
            maxWidth: maxWidth
        ).map { ShareLineBreak(start: Int($0.start), end: Int($0.end), width: $0.width) }
    }

    public func planCard(_ request: ShareCardRequest) -> ShareCardPlan {
        let aspect: BayaanFFI.FfiShareCardAspect = switch request.aspect {
        case .square1x1: .square1x1
        case .story9x16: .story9x16
        case .landscape16x9: .landscape16x9
        }
        let theme: BayaanFFI.FfiShareCardTheme = switch request.theme {
        case let .classic(mode): .classic(mode: mode == .dark ? .dark : .light)
        case let .reading(themeId): .reading(themeId: themeId)
        case let .customGradient(fromARGB, toARGB, angleDeg):
            .customGradient(from: fromARGB, to: toARGB, angleDeg: angleDeg)
        }
        let ffiRequest = FfiShareCardRequest(
            aspect: aspect,
            theme: theme,
            surahNumber: UInt32(request.surahNumber),
            surahName: request.surahName,
            ayahStart: UInt32(request.ayahStart),
            ayahEnd: UInt32(request.ayahEnd),
            verse: FfiShareTextMeasure(wordWidths: request.verse.wordWidths, spaceWidth: request.verse.spaceWidth),
            translations: request.translations.map { FfiShareTextMeasure(wordWidths: $0.wordWidths, spaceWidth: $0.spaceWidth) },
            basmallahWidth: request.basmallahWidth,
            surahNameWidth: request.surahNameWidth,
            showWatermark: request.showWatermark,
            watermarkTextWidth: request.watermarkTextWidth
        )

        let plan: FfiShareCardPlan = UniFfiShareCardPlanner.planCard(ffiRequest)
        let bg: ShareCardBackground = switch plan.background {
        case let .solid(color): .solid(argb: color)
        case let .linear(from, to, angleDeg): .linear(fromARGB: from, toARGB: to, angleDeg: angleDeg)
        }
        let pal = ShareCardPalette(
            mode: plan.palette.mode == .dark ? .dark : .light,
            textARGB: plan.palette.text,
            secondaryARGB: plan.palette.secondary,
            dividerARGB: plan.palette.divider
        )

        return ShareCardPlan(
            width: Int(plan.width),
            height: Int(plan.height),
            padding: plan.padding,
            contentRect: ShareRect(
                x: plan.contentRect.x,
                y: plan.contentRect.y,
                width: plan.contentRect.width,
                height: plan.contentRect.height
            ),
            background: bg,
            palette: pal,
            citation: plan.citation,
            header: ShareHeaderPlan(
                citationFontSize: plan.header.citationFontSize,
                citationRect: ShareRect(
                    x: plan.header.citationRect.x,
                    y: plan.header.citationRect.y,
                    width: plan.header.citationRect.width,
                    height: plan.header.citationRect.height
                ),
                ruleRect: ShareRect(
                    x: plan.header.ruleRect.x,
                    y: plan.header.ruleRect.y,
                    width: plan.header.ruleRect.width,
                    height: plan.header.ruleRect.height
                )
            ),
            basmallah: plan.basmallah.map { b in
                ShareBasmallahPlan(
                    fontSize: b.fontSize,
                    rect: ShareRect(x: b.rect.x, y: b.rect.y, width: b.rect.width, height: b.rect.height)
                )
            },
            verse: ShareTextBlockPlan(
                fontSize: plan.verse.fontSize,
                lineHeight: plan.verse.lineHeight,
                rect: ShareRect(
                    x: plan.verse.rect.x,
                    y: plan.verse.rect.y,
                    width: plan.verse.rect.width,
                    height: plan.verse.rect.height
                ),
                lines: plan.verse.lines.map { ShareLineBreak(start: Int($0.start), end: Int($0.end), width: $0.width) }
            ),
            translations: plan.translations.map { block in
                ShareTextBlockPlan(
                    fontSize: block.fontSize,
                    lineHeight: block.lineHeight,
                    rect: ShareRect(
                        x: block.rect.x,
                        y: block.rect.y,
                        width: block.rect.width,
                        height: block.rect.height
                    ),
                    lines: block.lines.map { ShareLineBreak(start: Int($0.start), end: Int($0.end), width: $0.width) }
                )
            },
            watermark: plan.watermark.map { wm in
                ShareWatermarkPlan(
                    icon: ShareStarburstPlacement(
                        x: wm.icon.x,
                        y: wm.icon.y,
                        scale: wm.icon.scale,
                        width: wm.icon.width,
                        height: wm.icon.height
                    ),
                    textFontSize: wm.textFontSize,
                    textRect: ShareRect(
                        x: wm.textRect.x,
                        y: wm.textRect.y,
                        width: wm.textRect.width,
                        height: wm.textRect.height
                    )
                )
            },
            backdrop: ShareStarburstPlacement(
                x: plan.backdrop.x,
                y: plan.backdrop.y,
                scale: plan.backdrop.scale,
                width: plan.backdrop.width,
                height: plan.backdrop.height
            ),
            backdropAlpha: plan.backdropAlpha,
            overflow: plan.overflow
        )
    }
}
