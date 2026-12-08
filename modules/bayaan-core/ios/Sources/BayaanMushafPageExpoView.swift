import CoreGraphics
import CoreText
import ExpoModulesCore
import Foundation
import UIKit

/// Exact King Fahd Complex Surah Name QCF codepoints (`surah-name-qcf.ttf`)
/// matching `Bayaan/constants/surahNameGlyphs.ts` 1:1.
enum BayaanSurahGlyphTable {
    static let dividerChar: UniChar = 0xE000

    static let qcfCodepoints: [UInt32] = [
        // Surahs 1-21
        0xFC45, 0xFC46, 0xFC47, 0xFC4A, 0xFC4B, 0xFC4E, 0xFC4F, 0xFC51,
        0xFC52, 0xFC53, 0xFC55, 0xFC56, 0xFC58, 0xFC5A, 0xFC5B, 0xFC5C,
        0xFC5D, 0xFC5E, 0xFC61, 0xFC62, 0xFC64,
        // Surahs 22-114
        0xFB51, 0xFB52, 0xFB54, 0xFB55, 0xFB57, 0xFB58, 0xFB5A, 0xFB5B,
        0xFB5D, 0xFB5E, 0xFB60, 0xFB61, 0xFB63, 0xFB64, 0xFB66, 0xFB67,
        0xFB69, 0xFB6A, 0xFB6C, 0xFB6D, 0xFB6F, 0xFB70, 0xFB72, 0xFB73,
        0xFB75, 0xFB76, 0xFB78, 0xFB79, 0xFB7B, 0xFB7C, 0xFB7E, 0xFB7F,
        0xFB81, 0xFB82, 0xFB84, 0xFB85, 0xFB87, 0xFB88, 0xFB8A, 0xFB8B,
        0xFB8D, 0xFB8E, 0xFB90, 0xFB91, 0xFB93, 0xFB94, 0xFB96, 0xFB97,
        0xFB99, 0xFB9A, 0xFB9C, 0xFB9D, 0xFB9F, 0xFBA0, 0xFBA2, 0xFBA3,
        0xFBA5, 0xFBA6, 0xFBA8, 0xFBA9, 0xFBAB, 0xFBAC, 0xFBAE, 0xFBAF,
        0xFBB1, 0xFBB2, 0xFBB4, 0xFBB5, 0xFBB7, 0xFBB8, 0xFBBA, 0xFBBB,
        0xFBBD, 0xFBBE, 0xFBC0, 0xFBC1, 0xFBD3, 0xFBD4, 0xFBD6, 0xFBD7,
        0xFBD9, 0xFBDA, 0xFBDC, 0xFBDD, 0xFBDF, 0xFBE0, 0xFBE2, 0xFBE3,
        0xFBE5, 0xFBE6, 0xFBE8, 0xFBE9, 0xFBEB,
    ]

    static func qcfScalar(for surahNumber: UInt16) -> UnicodeScalar? {
        let idx = Int(surahNumber) - 1
        guard idx >= 0, idx < qcfCodepoints.count else { return nil }
        return UnicodeScalar(qcfCodepoints[idx])
    }
}

/// Parses CSS hex (`#RRGGBB`, `#RRGGBBAA`, `#RGB`) and `rgba(r,g,b,a)` / `rgb(r,g,b)` color strings.
internal enum BayaanColorParser {
    static func parse(_ raw: String?) -> UIColor? {
        guard let raw else { return nil }
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if s == "transparent" { return UIColor.clear }

        if s.hasPrefix("#") {
            let hex = String(s.dropFirst())
            var value: UInt64 = 0
            guard Scanner(string: hex).scanHexInt64(&value) else { return nil }
            switch hex.count {
            case 3:
                let r = CGFloat((value >> 8) & 0xF) / 15.0
                let g = CGFloat((value >> 4) & 0xF) / 15.0
                let b = CGFloat(value & 0xF) / 15.0
                return UIColor(red: r, green: g, blue: b, alpha: 1.0)
            case 6:
                let r = CGFloat((value >> 16) & 0xFF) / 255.0
                let g = CGFloat((value >> 8) & 0xFF) / 255.0
                let b = CGFloat(value & 0xFF) / 255.0
                return UIColor(red: r, green: g, blue: b, alpha: 1.0)
            case 8:
                let r = CGFloat((value >> 24) & 0xFF) / 255.0
                let g = CGFloat((value >> 16) & 0xFF) / 255.0
                let b = CGFloat((value >> 8) & 0xFF) / 255.0
                let a = CGFloat(value & 0xFF) / 255.0
                return UIColor(red: r, green: g, blue: b, alpha: a)
            default:
                return nil
            }
        }

        if s.hasPrefix("rgba(") || s.hasPrefix("rgb(") {
            guard let open = s.firstIndex(of: "("),
                  let close = s.lastIndex(of: ")")
            else { return nil }
            let inner = s[s.index(after: open)..<close]
            let parts = inner.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard parts.count >= 3 else { return nil }
            let r = CGFloat(parts[0]) / 255.0
            let g = CGFloat(parts[1]) / 255.0
            let b = CGFloat(parts[2]) / 255.0
            let a = parts.count >= 4 ? CGFloat(parts[3]) : 1.0
            return UIColor(red: r, green: g, blue: b, alpha: a)
        }

        return nil
    }
}

internal struct LineHighlightBand {
    let startChar: UInt32
    let endChar: UInt32
    let color: UIColor
    /// `"band"` (default rounded background), `"underline"` (dotted recitation mark), or `"caret"` (added-word caret).
    let style: String
}

internal enum BayaanMushafOverlayParser {
    static func parseLineCharColors(from rawLines: [String: [String: String]]) -> [Int: [UInt32: CGColor]] {
        var parsed: [Int: [UInt32: CGColor]] = [:]
        var colorCache: [String: CGColor] = [:]
        parsed.reserveCapacity(rawLines.count)
        for (lineStr, charMap) in rawLines {
            guard let lineIdx = Int(lineStr) else { continue }
            var perChar: [UInt32: CGColor] = [:]
            perChar.reserveCapacity(charMap.count)
            for (charStr, colorHex) in charMap {
                guard let charIdx = UInt32(charStr) else { continue }
                if let cached = colorCache[colorHex] {
                    perChar[charIdx] = cached
                } else if let parsedColor = BayaanColorParser.parse(colorHex)?.cgColor {
                    colorCache[colorHex] = parsedColor
                    perChar[charIdx] = parsedColor
                }
            }
            if !perChar.isEmpty {
                parsed[lineIdx] = perChar
            }
        }
        return parsed
    }

    static func parseLineHighlights(from rawLines: [String: [[String: Any]]]) -> [Int: [LineHighlightBand]] {
        var parsed: [Int: [LineHighlightBand]] = [:]
        var colorCache: [String: UIColor] = [:]
        parsed.reserveCapacity(rawLines.count)
        for (lineStr, entries) in rawLines {
            guard let lineIdx = Int(lineStr) else { continue }
            var bands: [LineHighlightBand] = []
            bands.reserveCapacity(entries.count)
            for entry in entries {
                guard let s = entry["start"] as? Int,
                      let e = entry["end"] as? Int,
                      let colorStr = entry["color"] as? String
                else { continue }
                let style = (entry["style"] as? String) ?? "band"
                let color: UIColor?
                if let cached = colorCache[colorStr] {
                    color = cached
                } else if let c = BayaanColorParser.parse(colorStr) {
                    colorCache[colorStr] = c
                    color = c
                } else {
                    color = nil
                }
                if let color, s >= 0, e >= s {
                    bands.append(LineHighlightBand(
                        startChar: UInt32(s),
                        endChar: UInt32(e),
                        color: color,
                        style: style
                    ))
                }
            }
            if !bands.isEmpty {
                parsed[lineIdx] = bands
            }
        }
        return parsed
    }
}

internal struct LineCharTouchHit {
    let lineIndex: Int
    let charIndex: Int
    let surah: UInt16
    let ayah: UInt16
    let position: UInt16
}

/// Pure CoreGraphics / CoreText Digital Khatt Mushaf canvas backed by Rust HarfBuzz (`rustybuzz`).
internal final class BayaanMushafCanvasView: UIView {
    struct RenderState {
        var shapedPage: FfiShapedPage?
        var textColor: UIColor = .label
        var dividerColor: UIColor = .secondaryLabel
        var backgroundColor: UIColor?
        var darkMode: Bool = false
        var tajweedEnabled: Bool = false
        var arabicTextWeight: String = "normal"
        var disableShortPageCentering: Bool = false
        var contentWidth: CGFloat = 374
        var contentHeight: CGFloat = 620
        var contentMarginLeft: CGFloat = 8
        var paddingTop: CGFloat = 130
        var paddingHorizontal: CGFloat = 8
        var baseLineHeight: CGFloat = 41
        var selectedVerseKeys: Set<String> = []
        var activePlayingVerseKey: String?
        var activeWordPosition: Int = -1
        var highlightsByVerse: [String: UIColor] = [:]
        /// Exact per-line char-index foreground color overrides (Allah/Rabb spans, Rewayah rules/Silah,
        /// memorisation hidden text `rgba(0,0,0,0)`, and live recitation mistake colors).
        var lineCharColors: [Int: [UInt32: CGColor]] = [:]
        /// Exact per-line char-range highlights (`band`, `underline`, `caret`) matching `SkiaLine.tsx` 1:1.
        /// When `useUnifiedLineHighlights` is true, these cover ALL layers (diffs, themes, bookmarks,
        /// persistent highlights, playback, basmala playback, selection, recitation, and search word flash).
        var lineHighlights: [Int: [LineHighlightBand]] = [:]
        var useUnifiedLineHighlights: Bool = false
        var recitationWordStatuses: [String: String] = [:]
        var allahNameHighlightColor: CGColor? = nil
        var recitationHideText: Bool = false
    }

    struct LineSlot {
        let lineIndex: Int
        let line: FfiShapedLine
        let yTop: CGFloat
        let slotHeight: CGFloat
        let xShift: CGFloat
    }

    var state = RenderState() {
        didSet { setNeedsDisplay() }
    }

    var onTapLineChar: ((Int, Int) -> Void)?
    var onVerseDragStart: ((LineCharTouchHit) -> Void)?
    var onVerseDragUpdate: ((LineCharTouchHit) -> Void)?
    var onVerseDragEnd: ((LineCharTouchHit) -> Void)?

    private var lastLineSlots: [LineSlot] = []
    private var draggingStartHit: LineCharTouchHit?
    private var draggingLastHit: LineCharTouchHit?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        layer.contentsScale = UIScreen.main.scale

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.cancelsTouchesInView = false
        addGestureRecognizer(tap)

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 0.4
        longPress.allowableMovement = 14
        addGestureRecognizer(longPress)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        let pt = recognizer.location(in: self)
        if let hit = hitTestLineChar(at: pt) {
            onTapLineChar?(hit.lineIndex, hit.charIndex)
        } else {
            onTapLineChar?(-1, -1)
        }
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        let pt = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            if let hit = hitTestLineChar(at: pt) {
                draggingStartHit = hit
                draggingLastHit = hit
                onVerseDragStart?(hit)
            } else {
                draggingStartHit = nil
                draggingLastHit = nil
            }
        case .changed:
            guard draggingStartHit != nil, let hit = hitTestLineChar(at: pt) else { return }
            if hit.lineIndex != draggingLastHit?.lineIndex || hit.charIndex != draggingLastHit?.charIndex {
                draggingLastHit = hit
                onVerseDragUpdate?(hit)
            }
        case .ended, .cancelled, .failed:
            if let endHit = draggingLastHit ?? draggingStartHit {
                onVerseDragEnd?(endHit)
            }
            draggingStartHit = nil
            draggingLastHit = nil
        default:
            break
        }
    }

    private func hitTestLineChar(at point: CGPoint) -> LineCharTouchHit? {
        for slot in lastLineSlots where slot.line.lineType != .surahName {
            guard point.y >= slot.yTop - 3, point.y <= slot.yTop + slot.slotHeight + 3 else {
                continue
            }
            let localX = point.x - slot.xShift

            // 1. Resolve exact character index from shaped glyphs on this line
            var hitCharIndex: Int?
            if !slot.line.glyphs.isEmpty {
                var bestDist = CGFloat.greatestFiniteMagnitude
                var bestCluster: UInt32 = 0
                for g in slot.line.glyphs {
                    let gx = CGFloat(g.x)
                    let gw = max(2, CGFloat(g.xAdvance))
                    if localX >= gx - 2 && localX <= gx + gw + 2 {
                        bestCluster = g.cluster
                        bestDist = 0
                        break
                    }
                    let mid = gx + gw * 0.5
                    let dist = abs(mid - localX)
                    if dist < bestDist {
                        bestDist = dist
                        bestCluster = g.cluster
                    }
                }
                if bestDist <= 42 {
                    hitCharIndex = Int(bestCluster)
                }
            }

            // 2. Resolve surah / ayah / word position from shaped word runs (0 for basmallah)
            var surah: UInt16 = 0
            var ayah: UInt16 = 0
            var position: UInt16 = 0
            for word in slot.line.words {
                let left = CGFloat(word.x) - 3
                let right = CGFloat(word.x + word.width) + 3
                if localX >= left && localX <= right {
                    surah = word.verseKey.surah
                    ayah = word.verseKey.ayah
                    position = word.position
                    break
                }
            }
            if surah == 0,
               let nearest = slot.line.words.min(by: { a, b in
                   let midA = CGFloat(a.x + a.width * 0.5)
                   let midB = CGFloat(b.x + b.width * 0.5)
                   return abs(midA - localX) < abs(midB - localX)
               }),
               abs(CGFloat(nearest.x + nearest.width * 0.5) - localX) <= 42 {
                surah = nearest.verseKey.surah
                ayah = nearest.verseKey.ayah
                position = nearest.position
            }

            if let charIdx = hitCharIndex {
                return LineCharTouchHit(
                    lineIndex: slot.lineIndex,
                    charIndex: charIdx,
                    surah: surah,
                    ayah: ayah,
                    position: position
                )
            }
        }
        return nil
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }

        if let bg = state.backgroundColor {
            ctx.setFillColor(bg.cgColor)
            ctx.fill(bounds)
        }

        guard let page = state.shapedPage else {
            lastLineSlots = []
            return
        }

        let lines = page.lines
        let host = BayaanCoreEngineHost.shared

        // Exact shipped Bayaan geometry from SkiaPage.tsx & constants.ts
        let contentW = max(1, state.contentWidth > 1 ? state.contentWidth : bounds.width - state.paddingHorizontal * 2)
        let contentH = max(1, state.contentHeight > 1 ? state.contentHeight : bounds.height - state.paddingTop - 100)
        let baseLineH = state.baseLineHeight > 1 ? state.baseLineHeight : (contentH / 15.0)
        let scale = contentW / 17000.0
        let dkMargin = 400.0 * scale
        let lineAreaW = max(1, contentW - 2.0 * dkMargin)

        let isShortCentered = !state.disableShortPageCentering &&
            (page.pageNumber <= 2 || (page.script == .indoPak && page.pageNumber == 610))
        let totalBlockH = CGFloat(max(1, lines.count)) * baseLineH
        let startY: CGFloat = isShortCentered
            ? state.paddingTop + max(0, (contentH - totalBlockH) * 0.5)
            : state.paddingTop

        let shapedViewportW = CGFloat(max(1, page.viewportWidth))
        let lineXOrigin = state.contentMarginLeft + dkMargin
        let xShift = lineXOrigin + max(0, (lineAreaW - shapedViewportW) * 0.5)

        var slots: [LineSlot] = []
        slots.reserveCapacity(lines.count)
        for (idx, line) in lines.enumerated() {
            // Exact parity with `calculateLineYPositions` in components/mushaf/constants.ts:
            // every line gets uniform `baseLineHeight` indexed sequentially by `idx`.
            let yTop = startY + CGFloat(idx) * baseLineH
            slots.append(LineSlot(lineIndex: idx, line: line, yTop: yTop, slotHeight: baseLineH, xShift: xShift))
        }
        lastLineSlots = slots

        let textCGColor = state.textColor.cgColor
        let dividerCGColor = state.dividerColor.cgColor
        let fontFilename = BayaanCoreEngineHost.fontFilename(for: page.script)

        // 1. Background highlights (on BOTH ayah AND basmallah lines, matching SkiaLine.tsx 1:1)
        for slot in slots where slot.line.lineType != .surahName {
            drawBackgroundHighlights(ctx: ctx, slot: slot)
        }

        // 2. Foreground calligraphy: Surah headers + HarfBuzz positioned glyphs
        for slot in slots {
            switch slot.line.lineType {
            case .surahName:
                drawSurahHeader(
                    ctx: ctx,
                    surahNumber: slot.line.surahNumber ?? 1,
                    yTop: slot.yTop,
                    lineHeight: slot.slotHeight,
                    xOrigin: lineXOrigin,
                    pageWidth: lineAreaW,
                    dividerColor: dividerCGColor,
                    nameColor: textCGColor,
                    hasLineAbove: slot.lineIndex > 0,
                    host: host
                )
            case .basmallah, .ayah:
                drawShapedLineGlyphs(
                    ctx: ctx,
                    slot: slot,
                    fontFilename: fontFilename,
                    defaultColor: textCGColor,
                    host: host
                )
            }
        }

        // 3. Foreground recitation decorations (dotted mistake underlines + added-word carets)
        for slot in slots where slot.line.lineType != .surahName {
            drawForegroundHighlightDecorations(ctx: ctx, slot: slot, maxRightX: lineXOrigin + lineAreaW)
        }
    }

    private func fillPill(ctx: CGContext, minX: CGFloat, maxX: CGFloat, y: CGFloat, height: CGFloat, color: UIColor) {
        let rect = CGRect(x: minX - 2, y: y, width: max(6, (maxX - minX) + 4), height: height)
        let path = UIBezierPath(roundedRect: rect, cornerRadius: 4)
        ctx.saveGState()
        ctx.setFillColor(color.cgColor)
        ctx.addPath(path.cgPath)
        ctx.fillPath()
        ctx.restoreGState()
    }

    private func charRangeBounds(in slot: LineSlot, startChar: UInt32, endChar: UInt32) -> (minX: CGFloat, maxX: CGFloat)? {
        guard !slot.line.glyphs.isEmpty else { return nil }
        var minX = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        for g in slot.line.glyphs {
            if g.cluster >= startChar && g.cluster <= endChar {
                let gx = slot.xShift + CGFloat(g.x)
                let gw = max(CGFloat(g.xAdvance), 2)
                minX = min(minX, gx)
                maxX = max(maxX, gx + gw)
            }
        }
        if minX < maxX {
            return (minX, maxX)
        }
        // Fallback for basmallah playback (highlight spans whole line)
        if slot.line.lineType == .basmallah && startChar == 0 && endChar > 0 {
            for g in slot.line.glyphs {
                let gx = slot.xShift + CGFloat(g.x)
                let gw = max(CGFloat(g.xAdvance), 2)
                minX = min(minX, gx)
                maxX = max(maxX, gx + gw)
            }
            if minX < maxX {
                return (minX, maxX)
            }
        }
        return nil
    }

    private func drawBackgroundHighlights(ctx: CGContext, slot: LineSlot) {
        let bandY = slot.yTop + slot.slotHeight * 0.11
        let bandH = slot.slotHeight * 0.78

        // Unified char-range background bands from origin/develop's SkiaPage / MushafPageContent pipeline:
        // Rewayah diffs < Themes < Bookmarks < Colored highlights < Recited ayat < Playback/Basmala < Selection < Current word / Search flash
        if let bands = state.lineHighlights[slot.lineIndex], !bands.isEmpty {
            for band in bands where band.style != "underline" && band.style != "caret" {
                if let bounds = charRangeBounds(in: slot, startChar: band.startChar, endChar: band.endChar) {
                    fillPill(ctx: ctx, minX: bounds.minX, maxX: bounds.maxX, y: bandY, height: bandH, color: band.color)
                }
            }
        }

        // If caller supplied unified `lineHighlightsJson`, skip legacy verse-key pass to avoid double painting.
        if state.useUnifiedLineHighlights || slot.line.lineType != .ayah {
            return
        }

        let playbackBg = state.textColor.withAlphaComponent(state.darkMode ? 0.10 : 0.12)
        let activeWordBg = state.textColor.withAlphaComponent(state.darkMode ? 0.22 : 0.20)
        let selectionBg = state.textColor.withAlphaComponent(state.darkMode ? 0.15 : 0.18)

        // Layers 0-3: Merge consecutive words on the same line sharing the same verse highlight
        // into one seamless continuous rounded pill (matches SkiaLine.tsx RoundedRect r=4 1:1).
        struct VerseSpanRun {
            var verseKey: String
            var color: UIColor
            var minX: CGFloat
            var maxX: CGFloat
        }

        var mergedVerseRuns: [VerseSpanRun] = []
        var wordOverlayPills: [(minX: CGFloat, maxX: CGFloat, color: UIColor)] = []

        for word in slot.line.words {
            let verseKey = "\(word.verseKey.surah):\(word.verseKey.ayah)"
            let wLeft = slot.xShift + CGFloat(word.x)
            let wRight = wLeft + max(4, CGFloat(word.width))

            // Word-level overlays (Tilawa live statuses + word karaoke) stay crisp per-word
            let recKey = "\(verseKey):\(word.position)"
            let recStatus = !word.isAyahEnd ? state.recitationWordStatuses[recKey] : nil
            if let recStatus, recStatus != "pending" {
                let recColor: UIColor?
                switch recStatus {
                case "current":
                    recColor = UIColor(red: 0.08, green: 0.72, blue: 0.65, alpha: state.darkMode ? 0.38 : 0.28)
                case "revealed":
                    recColor = UIColor(red: 0.13, green: 0.77, blue: 0.37, alpha: state.darkMode ? 0.24 : 0.18)
                case "mistake":
                    recColor = UIColor(red: 0.94, green: 0.27, blue: 0.27, alpha: state.darkMode ? 0.36 : 0.26)
                case "skipped":
                    recColor = UIColor(red: 0.96, green: 0.62, blue: 0.04, alpha: state.darkMode ? 0.30 : 0.22)
                default:
                    recColor = nil
                }
                if let recColor {
                    wordOverlayPills.append((wLeft, wRight, recColor))
                }
                continue
            }

            if state.activePlayingVerseKey == verseKey,
               state.activeWordPosition > 0,
               Int(word.position) == state.activeWordPosition,
               !word.isAyahEnd {
                wordOverlayPills.append((wLeft, wRight, activeWordBg))
            }

            // Verse-level highlight priority: Selection > Playback > Persistent/Theme
            let verseFill: UIColor?
            if state.selectedVerseKeys.contains(verseKey) {
                verseFill = selectionBg
            } else if state.activePlayingVerseKey == verseKey {
                verseFill = playbackBg
            } else if let customBg = state.highlightsByVerse[verseKey] {
                verseFill = customBg
            } else {
                verseFill = nil
            }

            guard let verseFill else { continue }

            // Merge with previous run if same verse & same fill (words are ordered RTL along the line)
            if var last = mergedVerseRuns.last,
               last.verseKey == verseKey,
               last.color == verseFill {
                last.minX = min(last.minX, wLeft)
                last.maxX = max(last.maxX, wRight)
                mergedVerseRuns[mergedVerseRuns.count - 1] = last
            } else {
                mergedVerseRuns.append(VerseSpanRun(
                    verseKey: verseKey,
                    color: verseFill,
                    minX: wLeft,
                    maxX: wRight
                ))
            }
        }

        for run in mergedVerseRuns {
            fillPill(ctx: ctx, minX: run.minX, maxX: run.maxX, y: bandY, height: bandH, color: run.color)
        }
        for pill in wordOverlayPills {
            fillPill(ctx: ctx, minX: pill.minX, maxX: pill.maxX, y: bandY, height: bandH, color: pill.color)
        }
    }

    private func drawForegroundHighlightDecorations(ctx: CGContext, slot: LineSlot, maxRightX: CGFloat) {
        guard let bands = state.lineHighlights[slot.lineIndex], !bands.isEmpty else { return }
        let fontSize = CGFloat(max(12, slot.line.effectiveFontSize))
        let dotWidth = max(1.5, fontSize * 0.07)
        let bandBottom = slot.yTop + slot.slotHeight * 0.89

        for band in bands where band.style == "underline" || band.style == "caret" {
            guard let bounds = charRangeBounds(in: slot, startChar: band.startChar, endChar: band.endChar) else {
                continue
            }
            ctx.saveGState()
            ctx.setStrokeColor(band.color.cgColor)
            ctx.setLineWidth(dotWidth)
            ctx.setLineCap(.round)

            if band.style == "underline" {
                let y = bandBottom - dotWidth * 0.5
                ctx.setLineDash(phase: 0, lengths: [0.01, dotWidth * 2.2])
                ctx.move(to: CGPoint(x: bounds.minX + dotWidth, y: y))
                ctx.addLine(to: CGPoint(x: max(bounds.minX + dotWidth, bounds.maxX - dotWidth), y: y))
                ctx.strokePath()
            } else if band.style == "caret" {
                // Inverted-V caret in the gap right before the word (RTL: right edge of word).
                let half = fontSize * 0.10
                let caretHeight = fontSize * 0.28
                let x = min(bounds.maxX + half * 1.5, maxRightX - half)
                let top = CGPoint(x: x, y: bandBottom - caretHeight)
                ctx.move(to: top)
                ctx.addLine(to: CGPoint(x: x - half, y: bandBottom))
                ctx.move(to: top)
                ctx.addLine(to: CGPoint(x: x + half, y: bandBottom))
                ctx.strokePath()
            }
            ctx.restoreGState()
        }
    }

    private func drawSurahHeader(
        ctx: CGContext,
        surahNumber: UInt16,
        yTop: CGFloat,
        lineHeight: CGFloat,
        xOrigin: CGFloat,
        pageWidth: CGFloat,
        dividerColor: CGColor,
        nameColor: CGColor,
        hasLineAbove: Bool,
        host: BayaanCoreEngineHost
    ) {
        let topInset = hasLineAbove ? lineHeight * 0.08 : 0
        let contentH = lineHeight - topInset
        let centerX = xOrigin + pageWidth * 0.5
        let centerY = yTop + topInset + contentH * 0.5

        var scaledDividerSize = lineHeight * 0.95
        if let probeFont = host.ctFont(filename: "quran-common.ttf", size: 100) {
            var ch = BayaanSurahGlyphTable.dividerChar
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(probeFont, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(probeFont, .horizontal, &gid, &adv, 1)
                if adv.width > 0 {
                    scaledDividerSize = 100.0 * (pageWidth / adv.width)
                }
                if let dividerFont = host.ctFont(filename: "quran-common.ttf", size: scaledDividerSize) {
                    let bbox = CTFontGetBoundingRectsForGlyphs(dividerFont, .horizontal, &gid, nil, 1)
                    let x = -(bbox.origin.x + bbox.width * 0.5)
                    let yOff = -(bbox.origin.y + bbox.height * 0.5)

                    ctx.saveGState()
                    ctx.translateBy(x: centerX, y: centerY)
                    ctx.scaleBy(x: 1.0, y: -0.85)
                    ctx.setFillColor(dividerColor)
                    var pos = CGPoint(x: x, y: yOff)
                    CTFontDrawGlyphs(dividerFont, &gid, &pos, 1, ctx)
                    ctx.restoreGState()
                }
            }
        }

        let nameSize = scaledDividerSize * 0.40
        if let scalar = BayaanSurahGlyphTable.qcfScalar(for: surahNumber),
           let qcfFont = host.ctFont(filename: "surah-name-qcf.ttf", size: nameSize) {
            var ch = UniChar(scalar.value)
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(qcfFont, &ch, &gid, 1), gid != 0 {
                let bbox = CTFontGetBoundingRectsForGlyphs(qcfFont, .horizontal, &gid, nil, 1)
                let x = -(bbox.origin.x + bbox.width * 0.5)
                let yOff = -(bbox.origin.y + bbox.height * 0.5)
                let layerRect = CGRect(x: xOrigin, y: yTop, width: pageWidth, height: lineHeight)

                // `surah-name-qcf.ttf` is a COLR/CPAL color font whose embedded palette
                // paints glyphs black. Rendering inside a transparency layer and tinting
                // with `.sourceIn` guarantees crisp exact `nameColor` across Light, Dark,
                // and Sepia reading themes.
                ctx.saveGState()
                ctx.beginTransparencyLayer(in: layerRect, auxiliaryInfo: nil)
                ctx.saveGState()
                ctx.translateBy(x: centerX, y: centerY)
                ctx.scaleBy(x: 1.0, y: -1.0)
                ctx.setFillColor(nameColor)
                var pos = CGPoint(x: x, y: yOff)
                CTFontDrawGlyphs(qcfFont, &gid, &pos, 1, ctx)
                ctx.restoreGState()
                ctx.setBlendMode(.sourceIn)
                ctx.setFillColor(nameColor)
                ctx.fill(layerRect)
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            }
        }
    }

    private func computeStrokeWidth(fontSize: CGFloat) -> CGFloat {
        // Exact formula from Bayaan/utils/skiaTextWeight.ts
        switch state.arabicTextWeight.lowercased() {
        case "medium":
            return max(0.25, fontSize * 0.015)
        case "bold":
            return max(0.45, fontSize * 0.028)
        default:
            return 0
        }
    }

    private func drawShapedLineGlyphs(
        ctx: CGContext,
        slot: LineSlot,
        fontFilename: String,
        defaultColor: CGColor,
        host: BayaanCoreEngineHost
    ) {
        let line = slot.line
        guard !line.glyphs.isEmpty else { return }

        let fontSize = CGFloat(max(10, line.effectiveFontSize))
        guard let ctFont = host.ctFont(filename: fontFilename, size: fontSize) else {
            return
        }

        let ascent = CTFontGetAscent(ctFont)
        let descent = CTFontGetDescent(ctFont)
        // Exact parity with SkiaLine.tsx (TextHeightBehavior.DisableAll + justifiedLineStrut):
        // SkParagraph rounds the strut alphabetic baseline to integer logical points (`round(ascent)`).
        // Ayah lines (and Basmallah on pages 1-2) are top-aligned inside their slot (`yTop + round(ascent)`);
        // decorative Basmallah lines on pages > 2 are vertically centered inside their slot.
        let pageNum = state.shapedPage?.pageNumber ?? 3
        let roundedAscent = ascent.rounded()
        let baselineY: CGFloat
        if line.lineType == .basmallah && pageNum != 1 && pageNum != 2 {
            let pHeight = (ascent + descent).rounded()
            let adjustedYTop = slot.yTop + max(0, (slot.slotHeight - pHeight) * 0.5)
            baselineY = adjustedYTop + roundedAscent
        } else {
            baselineY = slot.yTop + roundedAscent
        }

        var clusterColorMap: [UInt32: CGColor] = [:]
        // Base layer: 26-rule QPC Tajweed spans
        if state.tajweedEnabled && !line.tajweedSpans.isEmpty {
            for span in line.tajweedSpans {
                let argb = span.colorArgb
                let a = CGFloat((argb >> 24) & 0xFF) / 255.0
                let r = CGFloat((argb >> 16) & 0xFF) / 255.0
                let g = CGFloat((argb >> 8) & 0xFF) / 255.0
                let b = CGFloat(argb & 0xFF) / 255.0
                let color = UIColor(red: r, green: g, blue: b, alpha: a > 0 ? a : 1.0).cgColor
                if span.startChar < span.endChar {
                    for c in span.startChar..<span.endChar {
                        clusterColorMap[c] = color
                    }
                }
            }
        }

        // Native Allah Name highlight (exact Arabic stripped-skeleton match for لَفْظ الجلالة)
        if let allahColor = state.allahNameHighlightColor, !line.words.isEmpty {
            for word in line.words where !word.isAyahEnd && Self.isAllahNameToken(word.text) {
                for g in word.glyphs {
                    clusterColorMap[g.cluster] = allahColor
                }
            }
        }

        // Native Tilawa hide-and-reveal memorization mask
        if state.recitationHideText && !line.words.isEmpty {
            let clearColor = UIColor.clear.cgColor
            for word in line.words where !word.isAyahEnd {
                let recKey = "\(word.verseKey.surah):\(word.verseKey.ayah):\(word.position)"
                let st = state.recitationWordStatuses[recKey]
                if st == nil || st == "pending" {
                    for g in word.glyphs {
                        clusterColorMap[g.cluster] = clearColor
                    }
                }
            }
        }

        // Top foreground layer: Rewayah foreground categories (+ Silah) + Allah/Rabb exact char spans
        // (overrides Tajweed on overlap, matching SkiaPage.tsx + SkiaLine.tsx 1:1)
        if let overrides = state.lineCharColors[slot.lineIndex], !overrides.isEmpty {
            for (charIdx, color) in overrides {
                clusterColorMap[charIdx] = color
            }
        }

        ctx.saveGState()
        // Match Skia grayscale antialiasing + subpixel glyph positioning (no LCD font-smoothing thickening).
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldSmoothFonts(false)
        ctx.setAllowsFontSmoothing(false)
        ctx.setAllowsFontSubpixelPositioning(true)
        ctx.setShouldSubpixelPositionFonts(true)
        ctx.setAllowsFontSubpixelQuantization(false)
        ctx.setShouldSubpixelQuantizeFonts(false)
        ctx.translateBy(x: slot.xShift, y: baselineY)
        ctx.scaleBy(x: 1.0, y: -1.0)

        let strokeW = computeStrokeWidth(fontSize: fontSize)
        if strokeW > 0 {
            ctx.setLineWidth(strokeW)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.setTextDrawingMode(.fillStroke)
        } else {
            ctx.setTextDrawingMode(.fill)
        }

        var batchGlyphs: [CGGlyph] = []
        var batchPositions: [CGPoint] = []
        batchGlyphs.reserveCapacity(line.glyphs.count)
        batchPositions.reserveCapacity(line.glyphs.count)
        var currentColor: CGColor = defaultColor

        func flushBatch() {
            guard !batchGlyphs.isEmpty else { return }
            ctx.setFillColor(currentColor)
            if strokeW > 0 {
                ctx.setStrokeColor(currentColor)
            }
            CTFontDrawGlyphs(ctFont, &batchGlyphs, &batchPositions, batchGlyphs.count, ctx)
            batchGlyphs.removeAll(keepingCapacity: true)
            batchPositions.removeAll(keepingCapacity: true)
        }

        for g in line.glyphs {
            let color = clusterColorMap[g.cluster] ?? defaultColor
            if color != currentColor {
                flushBatch()
                currentColor = color
            }
            batchGlyphs.append(CGGlyph(g.glyphId))
            batchPositions.append(CGPoint(x: CGFloat(g.x), y: CGFloat(g.yOffset)))
        }
        flushBatch()

        ctx.restoreGState()
    }

    private static let allahTokenSkeletons: Set<String> = [
        "الله", "لله", "بالله", "والله", "فالله", "تالله",
        "ولله", "فلله", "ابالله", "اللهم", "فبالله", "وبالله",
    ]

    private static func isAllahNameToken(_ raw: String) -> Bool {
        var scalars = String.UnicodeScalarView()
        for sc in raw.unicodeScalars {
            let v = sc.value
            // Keep base Arabic letters only; normalize alef wasla / alef forms to plain alef
            if v == 0x0671 || v == 0x0622 || v == 0x0623 || v == 0x0625 {
                scalars.append(UnicodeScalar(0x0627)!)
            } else if v >= 0x0621 && v <= 0x064A {
                scalars.append(sc)
            }
        }
        return allahTokenSkeletons.contains(String(scalars))
    }
}

/// Expo Native View bridging React Native props/events to `BayaanMushafCanvasView`.
public final class BayaanMushafPageExpoView: ExpoView {
    private let canvasView = BayaanMushafCanvasView()

    let onTapEmpty = EventDispatcher()
    let onVerseDragStart = EventDispatcher()
    let onVerseDragUpdate = EventDispatcher()
    let onVerseDragEnd = EventDispatcher()
    let onPageReady = EventDispatcher()

    // Shaping inputs
    private var pageNumber: Int = 1
    private var scriptRaw: String = "madani_1421"
    private var rewayahRaw: String = "hafs"
    private var darkMode: Bool = false
    private var tajweedEnabled: Bool = false
    private var contentWidth: Double = 374

    private var lastShapeKey: BayaanShapeCacheKey?
    private var shapeGeneration: UInt64 = 0
    private var lastHighlightsJson: String = ""
    private var lastLineCharColorsJson: String = ""
    private var lastLineHighlightsJson: String = ""
    private var lastRecitationJson: String = ""
    private var pendingShapeNeeded = false
    private var hasReceivedProps = false
    private let createdAt = CFAbsoluteTimeGetCurrent()
    private var didLogFirstReady = false

    public required init(appContext: AppContext? = nil) {
        super.init(appContext: appContext)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false

        addSubview(canvasView)

        canvasView.onTapLineChar = { [weak self] lineIndex, charIndex in
            self?.onTapEmpty([
                "lineIndex": lineIndex,
                "charIndex": charIndex,
            ])
        }
        canvasView.onVerseDragStart = { [weak self] hit in
            self?.onVerseDragStart([
                "verseKey": "\(hit.surah):\(hit.ayah)",
                "surah": Int(hit.surah),
                "ayah": Int(hit.ayah),
                "wordPosition": Int(hit.position),
                "lineIndex": hit.lineIndex,
                "charIndex": hit.charIndex,
            ])
        }
        canvasView.onVerseDragUpdate = { [weak self] hit in
            self?.onVerseDragUpdate([
                "verseKey": "\(hit.surah):\(hit.ayah)",
                "surah": Int(hit.surah),
                "ayah": Int(hit.ayah),
                "wordPosition": Int(hit.position),
                "lineIndex": hit.lineIndex,
                "charIndex": hit.charIndex,
            ])
        }
        canvasView.onVerseDragEnd = { [weak self] hit in
            self?.onVerseDragEnd([
                "verseKey": "\(hit.surah):\(hit.ayah)",
                "surah": Int(hit.surah),
                "ayah": Int(hit.ayah),
                "wordPosition": Int(hit.position),
                "lineIndex": hit.lineIndex,
                "charIndex": hit.charIndex,
            ])
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        canvasView.frame = bounds
        if hasReceivedProps && (pendingShapeNeeded || lastShapeKey == nil) {
            requestShapeIfNeeded()
        }
    }

    /// Called by Expo 58's `OnViewDidUpdateProps` once ALL props in a React commit
    /// have been applied. Guarantees we never shape with stale/default props mid-batch.
    func didFinishUpdatingProps() {
        hasReceivedProps = true
        if pendingShapeNeeded || lastShapeKey == nil {
            requestShapeIfNeeded()
        }
    }

    // MARK: - Prop Setters

    func setPageNumber(_ value: Int) {
        let clamped = max(1, min(610, value))
        guard clamped != pageNumber else { return }
        pageNumber = clamped
        pendingShapeNeeded = true
    }

    func setScript(_ value: String?) {
        let next = value ?? "madani_1421"
        guard next != scriptRaw else { return }
        scriptRaw = next
        pendingShapeNeeded = true
    }

    func setRewayah(_ value: String?) {
        let next = value ?? "hafs"
        guard next != rewayahRaw else { return }
        rewayahRaw = next
        pendingShapeNeeded = true
    }

    func setDarkMode(_ value: Bool) {
        guard value != darkMode else { return }
        darkMode = value
        canvasView.state.darkMode = value
        pendingShapeNeeded = true
    }

    func setTajweedEnabled(_ value: Bool) {
        guard value != tajweedEnabled else { return }
        tajweedEnabled = value
        canvasView.state.tajweedEnabled = value
        pendingShapeNeeded = true
    }

    func setTextColor(_ value: String?) {
        if let color = BayaanColorParser.parse(value) {
            canvasView.state.textColor = color
        }
    }

    func setDividerColor(_ value: String?) {
        if let color = BayaanColorParser.parse(value) {
            canvasView.state.dividerColor = color
        }
    }

    func setBackgroundColorHex(_ value: String?) {
        guard let value, !value.isEmpty, value != "transparent" else {
            canvasView.state.backgroundColor = nil
            return
        }
        canvasView.state.backgroundColor = BayaanColorParser.parse(value)
    }

    func setArabicTextWeight(_ value: String?) {
        canvasView.state.arabicTextWeight = value ?? "normal"
    }

    func setDisableShortPageCentering(_ value: Bool) {
        canvasView.state.disableShortPageCentering = value
    }

    func setContentWidth(_ value: Double) {
        let next = max(120, value)
        canvasView.state.contentWidth = CGFloat(next)
        if abs(next - contentWidth) >= 1.0 {
            contentWidth = next
            pendingShapeNeeded = true
        }
    }

    func setContentHeight(_ value: Double) {
        canvasView.state.contentHeight = CGFloat(max(80, value))
    }

    func setContentMarginLeft(_ value: Double) {
        canvasView.state.contentMarginLeft = CGFloat(value)
    }

    func setPaddingTop(_ value: Double) {
        canvasView.state.paddingTop = CGFloat(value)
    }

    func setPaddingHorizontal(_ value: Double) {
        canvasView.state.paddingHorizontal = CGFloat(value)
    }

    func setBaseLineHeight(_ value: Double) {
        canvasView.state.baseLineHeight = CGFloat(max(16, value))
    }

    func setSelectedVerseKeys(_ keys: [String]?) {
        canvasView.state.selectedVerseKeys = Set(keys ?? [])
    }

    func setActivePlayingVerseKey(_ key: String?) {
        canvasView.state.activePlayingVerseKey = (key?.isEmpty ?? true) ? nil : key
    }

    func setActiveWordPosition(_ pos: Int?) {
        canvasView.state.activeWordPosition = pos ?? -1
    }

    func setHighlightsJson(_ json: String?) {
        let next = json ?? ""
        guard next != lastHighlightsJson else { return }
        lastHighlightsJson = next
        guard !next.isEmpty,
              let data = next.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String]
        else {
            canvasView.state.highlightsByVerse = [:]
            return
        }
        var parsed: [String: UIColor] = [:]
        parsed.reserveCapacity(dict.count)
        for (vk, colorStr) in dict {
            if let color = BayaanColorParser.parse(colorStr) {
                parsed[vk] = color
            }
        }
        canvasView.state.highlightsByVerse = parsed
    }

    func setLineCharColorsJson(_ json: String?) {
        let next = json ?? ""
        guard next != lastLineCharColorsJson else { return }
        lastLineCharColorsJson = next
        guard !next.isEmpty,
              let data = next.data(using: .utf8),
              let rawLines = try? JSONSerialization.jsonObject(with: data) as? [String: [String: String]]
        else {
            canvasView.state.lineCharColors = [:]
            return
        }
        canvasView.state.lineCharColors = BayaanMushafOverlayParser.parseLineCharColors(from: rawLines)
    }

    func setLineHighlightsJson(_ json: String?) {
        let next = json ?? ""
        canvasView.state.useUnifiedLineHighlights = (json != nil)
        guard next != lastLineHighlightsJson else { return }
        lastLineHighlightsJson = next
        guard !next.isEmpty,
              let data = next.data(using: .utf8),
              let rawLines = try? JSONSerialization.jsonObject(with: data) as? [String: [[String: Any]]]
        else {
            canvasView.state.lineHighlights = [:]
            return
        }
        canvasView.state.lineHighlights = BayaanMushafOverlayParser.parseLineHighlights(from: rawLines)
    }

    func setWordBackgroundsJson(_ json: String?) {
        // Backwards-compatible alias when `lineHighlightsJson` is not set
        guard !canvasView.state.useUnifiedLineHighlights else { return }
        setLineHighlightsJson(json)
        canvasView.state.useUnifiedLineHighlights = false
    }

    func setRecitationWordStatusesJson(_ json: String?) {
        let next = json ?? ""
        guard next != lastRecitationJson else { return }
        lastRecitationJson = next
        guard !next.isEmpty,
              let data = next.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String]
        else {
            canvasView.state.recitationWordStatuses = [:]
            return
        }
        canvasView.state.recitationWordStatuses = dict
    }

    // MARK: - Shaping Trigger

    private func requestShapeIfNeeded() {
        let host = BayaanCoreEngineHost.shared
        let script = BayaanCoreEngineHost.parseScript(scriptRaw)
        let rewayah = BayaanCoreEngineHost.parseRewayah(rewayahRaw)
        let page = UInt16(max(1, min(script == .indoPak ? 610 : 604, pageNumber)))

        let effectiveContentW = contentWidth > 120 ? contentWidth : max(320, Double(bounds.width - 16))
        let scale = effectiveContentW / 17000.0
        let dkMargin = 400.0 * scale
        let lineWidthPx = Float(max(100.0, effectiveContentW - 2.0 * dkMargin))
        let fontSizePx = Float(max(12.0, 1000.0 * scale * 0.9))

        let key = host.makeCacheKey(
            script: script,
            rewayah: rewayah,
            page: page,
            widthPx: lineWidthPx,
            fontSizePx: fontSizePx,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled
        )

        if key == lastShapeKey, canvasView.state.shapedPage != nil {
            pendingShapeNeeded = false
            // Cancel any stale in-flight async shape from an older prop batch.
            shapeGeneration &+= 1
            return
        }

        // ALWAYS bump generation before synchronous cache hit OR async dispatch so
        // no earlier async completion can ever overwrite a newer page or rewayah.
        pendingShapeNeeded = false
        shapeGeneration &+= 1
        let expectedGen = shapeGeneration

        // Synchronous fast path if already in 16-page LRU cache (zero flash on open/swipe!)
        if let hit = host.cachedShapedPage(for: key) {
            lastShapeKey = key
            canvasView.state.shapedPage = hit
            if !didLogFirstReady {
                didLogFirstReady = true
                let ms = (CFAbsoluteTimeGetCurrent() - createdAt) * 1000.0
                NSLog("[BayaanCorePerf] Page %d (%@) ready in %.1fms (cacheHit=true, w=%.1f, fs=%.1f)", Int(page), rewayahRaw, ms, lineWidthPx, fontSizePx)
            }
            onPageReady(["pageNumber": Int(page), "cacheHit": true])
            host.prefetchNeighbors(
                around: page,
                script: script,
                rewayah: rewayah,
                widthPx: lineWidthPx,
                fontSizePx: fontSizePx,
                darkMode: darkMode,
                tajweedEnabled: tajweedEnabled
            )
            return
        }

        host.shapePageAsync(
            script: script,
            rewayah: rewayah,
            page: page,
            widthPx: lineWidthPx,
            fontSizePx: fontSizePx,
            darkMode: darkMode,
            tajweedEnabled: tajweedEnabled
        ) { [weak self] shaped in
            guard let self, self.shapeGeneration == expectedGen else { return }
            self.lastShapeKey = key
            self.canvasView.state.shapedPage = shaped
            if shaped != nil {
                if !self.didLogFirstReady {
                    self.didLogFirstReady = true
                    let ms = (CFAbsoluteTimeGetCurrent() - self.createdAt) * 1000.0
                    NSLog("[BayaanCorePerf] Page %d (%@) ready in %.1fms (cacheHit=false, w=%.1f, fs=%.1f)", Int(page), self.rewayahRaw, ms, lineWidthPx, fontSizePx)
                }
                self.onPageReady(["pageNumber": Int(page), "cacheHit": false])
            }
        }
    }
}
