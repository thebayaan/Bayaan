import CoreText
import ExpoModulesCore
import Foundation
import UIKit

// MARK: - Pure Native CoreText QCF 1440 Renderer (`QCFPage.tsx` + `QCFFontLoader.ts` + `QCFColorPalette.ts` 1:1)

struct BayaanQCFWord {
    let dkWordId: Int
    let location: String // "S:A:W"
    let surah: Int
    let ayah: Int
    let position: Int
    let code: String
}

struct BayaanQCFLine {
    let lineNumber: Int
    let kind: String      // "a" | "s" | "b"
    let surahNumber: Int
    let isCentered: Bool
    let words: [BayaanQCFWord]
}

struct BayaanQCFPageData {
    let pageNumber: Int
    let lines: [BayaanQCFLine]
    let ffiPage: FfiQcfPage
}

// MARK: - QCF Data & Font Loader (Downloads to `Documents/qcf-fonts/p{page}-v4.ttf` + CPAL/COLR Patcher)

final class BayaanQCFEngine {
    static let shared = BayaanQCFEngine()

    private let lock = NSLock()
    private var pagesCache: [Int: BayaanQCFPageData] = [:]
    private var loadedJson = false

    // 24-entry LRU cache of CGFont keyed by "p{page}-{variant}"
    private var fontCache: [String: CGFont] = [:]
    private var fontOrder: [String] = []
    private let maxCachedFonts = 24
    private var inFlightDownloads: [Int: [() -> Void]] = [:]

    private init() {}

    func getPage(_ pageNumber: Int) -> BayaanQCFPageData? {
        if let hit = lock.withLock({ pagesCache[pageNumber] }) { return hit }
        guard let engine = BayaanCoreEngineHost.shared.ensureEngine() else { return nil }
        if !loadedJson {
            ensureRustQcfLoaded(engine: engine)
        }
        guard let ffiPage = engine.qcfGetPage(pageNumber: UInt16(max(1, min(604, pageNumber)))) else {
            return nil
        }
        let mapped = BayaanQCFPageData(
            pageNumber: Int(ffiPage.pageNumber),
            lines: ffiPage.lines.map { l in
                let kindStr: String = {
                    switch l.lineType {
                    case .surahName: return "s"
                    case .basmallah: return "b"
                    case .ayah: return "a"
                    }
                }()
                return BayaanQCFLine(
                    lineNumber: Int(l.lineNumber),
                    kind: kindStr,
                    surahNumber: Int(l.surahNumber ?? 0),
                    isCentered: l.isCentered,
                    words: l.words.map { w in
                        BayaanQCFWord(
                            dkWordId: Int(w.id),
                            location: "\(w.surah):\(w.ayah):\(w.position)",
                            surah: Int(w.surah),
                            ayah: Int(w.ayah),
                            position: Int(w.position),
                            code: w.glyph
                        )
                    }
                )
            },
            ffiPage: ffiPage
        )
        lock.withLock { pagesCache[pageNumber] = mapped }
        return mapped
    }

    func getLineCount(_ pageNumber: Int) -> Int {
        if let engine = BayaanCoreEngineHost.shared.ensureEngine() {
            if !loadedJson { ensureRustQcfLoaded(engine: engine) }
            return Int(engine.qcfLineCount(pageNumber: UInt16(max(1, min(604, pageNumber)))))
        }
        return pageNumber <= 2 ? 8 : 15
    }

    private func ensureRustQcfLoaded(engine: BayaanEngine) {
        lock.withLock { loadedJson = true }
        if engine.qcfGetPage(pageNumber: 1) != nil { return }
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "qcf-pages", withExtension: "json"),
            Bundle.main.bundleURL.appendingPathComponent("assets/data/mushaf/qcf/qcf-pages.json"),
            Bundle.main.bundleURL.appendingPathComponent("assets/assets/data/mushaf/qcf/qcf-pages.json"),
        ]
        for cand in candidates {
            if let url = cand, FileManager.default.fileExists(atPath: url.path) {
                _ = try? engine.loadQcfPagesJsonFile(path: url.path)
                return
            }
        }
    }

    private func localFontURL(page: Int) -> URL? {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = docs.appendingPathComponent("qcf-fonts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("p\(page)-v4.ttf")
    }

    func cachedCGFont(page: Int, variant: String) -> CGFont? {
        let key = "p\(page)-\(variant)"
        return lock.withLock {
            if let hit = fontCache[key] {
                return hit
            }
            return nil
        }
    }

    func loadCGFont(page: Int, variant: String, completion: @escaping (CGFont?) -> Void) {
        if let hit = cachedCGFont(page: page, variant: variant) {
            completion(hit)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            if let url = self.localFontURL(page: page), FileManager.default.fileExists(atPath: url.path),
               let raw = try? Data(contentsOf: url), raw.count > 1024 {
                let font = self.buildAndCacheFont(raw: raw, page: page, variant: variant)
                DispatchQueue.main.async { completion(font) }
                self.prefetchNeighbors(around: page, variant: variant)
                return
            }
            self.downloadFont(page: page) { [weak self] in
                guard let self else { return }
                if let url = self.localFontURL(page: page),
                   let raw = try? Data(contentsOf: url), raw.count > 1024 {
                    let font = self.buildAndCacheFont(raw: raw, page: page, variant: variant)
                    DispatchQueue.main.async { completion(font) }
                    self.prefetchNeighbors(around: page, variant: variant)
                } else {
                    DispatchQueue.main.async { completion(nil) }
                }
            }
        }
    }

    private func prefetchNeighbors(around page: Int, variant: String) {
        let neighbors = [page + 1, page - 1, page + 2, page - 2, page + 3, page - 3]
            .filter { $0 >= 1 && $0 <= 604 }
        for n in neighbors {
            if cachedCGFont(page: n, variant: variant) != nil { continue }
            DispatchQueue.global(qos: .utility).async { [weak self] in
                guard let self, let url = self.localFontURL(page: n) else { return }
                if FileManager.default.fileExists(atPath: url.path),
                   let raw = try? Data(contentsOf: url), raw.count > 1024 {
                    _ = self.buildAndCacheFont(raw: raw, page: n, variant: variant)
                } else {
                    self.downloadFont(page: n) {}
                }
            }
        }
    }

    private func downloadFont(page: Int, completion: @escaping () -> Void) {
        let shouldStart: Bool = lock.withLock {
            if inFlightDownloads[page] != nil {
                inFlightDownloads[page]?.append(completion)
                return false
            }
            inFlightDownloads[page] = [completion]
            return true
        }
        guard shouldStart else { return }

        guard let remote = URL(string: "https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p\(page).ttf"),
              let dst = localFontURL(page: page)
        else {
            finishDownload(page: page)
            return
        }

        let task = URLSession.shared.downloadTask(with: remote) { [weak self] tmpURL, resp, err in
            defer { self?.finishDownload(page: page) }
            guard err == nil,
                  let http = resp as? HTTPURLResponse,
                  http.statusCode == 200,
                  let tmpURL
            else { return }
            let staging = dst.appendingPathExtension("download")
            try? FileManager.default.removeItem(at: staging)
            try? FileManager.default.moveItem(at: tmpURL, to: staging)
            try? FileManager.default.removeItem(at: dst)
            try? FileManager.default.moveItem(at: staging, to: dst)
        }
        task.resume()
    }

    private func finishDownload(page: Int) {
        let callbacks = lock.withLock { () -> [() -> Void] in
            defer { inFlightDownloads.removeValue(forKey: page) }
            return inFlightDownloads[page] ?? []
        }
        for cb in callbacks { cb() }
    }

    private func buildAndCacheFont(raw: Data, page: Int, variant: String) -> CGFont? {
        // Pure-Rust OpenType COLR/CPAL binary patcher (`bayaan-mushaf::patch_qcf_font_bytes`)
        let patched: Data = (variant == "v4")
            ? raw
            : patchQcfFontVariant(ttfBytes: raw, variant: variant)
        guard let provider = CGDataProvider(data: patched as CFData),
              let cgFont = CGFont(provider)
        else { return nil }

        let key = "p\(page)-\(variant)"
        lock.withLock {
            fontCache[key] = cgFont
            fontOrder.removeAll(where: { $0 == key })
            fontOrder.append(key)
            while fontOrder.count > maxCachedFonts {
                let oldest = fontOrder.removeFirst()
                fontCache.removeValue(forKey: oldest)
            }
        }
        return cgFont
    }
}

// MARK: - Pure CoreGraphics QCF 1440 Canvas View + Expo View Wrapper

final class BayaanQCFCanvasView: UIView {
    struct PlacedWord {
        let word: BayaanQCFWord
        let lineIndex: Int
        let x: CGFloat
        let width: CGFloat
        let yTop: CGFloat
        let height: CGFloat
        let baseline: CGFloat
        let fontSize: CGFloat
        let glyphs: [CGGlyph]
        let positions: [CGPoint]
    }

    var pageNumber: Int = 1 { didSet { reloadFontIfNeeded() } }
    var darkMode: Bool = false { didSet { reloadFontIfNeeded() } }
    var tajweedEnabled: Bool = false { didSet { reloadFontIfNeeded() } }
    var textColor: UIColor = UIColor(red: 6/255, green: 21/255, blue: 28/255, alpha: 1) { didSet { setNeedsDisplay() } }
    var dividerColor: UIColor = UIColor(red: 5/255, green: 44/255, blue: 57/255, alpha: 1) { didSet { setNeedsDisplay() } }
    var arabicTextWeight: String = "normal" { didSet { setNeedsDisplay() } }
    var contentWidth: CGFloat = 374 { didSet { setNeedsDisplay() } }
    var contentHeight: CGFloat = 644 { didSet { setNeedsDisplay() } }
    var contentMarginLeft: CGFloat = 8 { didSet { setNeedsDisplay() } }
    var paddingTop: CGFloat = 130 { didSet { setNeedsDisplay() } }
    var baseLineHeight: CGFloat = 42.93 { didSet { setNeedsDisplay() } }
    var centerOpeningPages: Bool = true { didSet { setNeedsDisplay() } }
    var selectedVerseKeys: Set<String> = [] { didSet { setNeedsDisplay() } }
    var activePlayingVerseKey: String? = nil { didSet { setNeedsDisplay() } }
    var highlightsByVerse: [String: UIColor] = [:] { didSet { setNeedsDisplay() } }

    var onTapEmpty: (() -> Void)?
    var onLongPressVerse: ((Int, Int, Int) -> Void)?
    var onReady: ((Int) -> Void)?

    private var activeCGFont: CGFont?
    private var loadedVariantKey: String = ""
    private var placedWords: [PlacedWord] = []
    private let spinner = UIActivityIndicatorView(style: .medium)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        spinner.hidesWhenStopped = true
        addSubview(spinner)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        addGestureRecognizer(tap)
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        lp.minimumPressDuration = 0.40
        addGestureRecognizer(lp)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        spinner.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    private var activeVariant: String {
        if !tajweedEnabled { return "v4-mono" }
        return darkMode ? "v4-dark" : "v4"
    }

    func reloadFontIfNeeded() {
        let variant = activeVariant
        let key = "p\(pageNumber)-\(variant)"
        guard key != loadedVariantKey || activeCGFont == nil else { return }
        loadedVariantKey = key
        let targetPage = pageNumber

        if let hit = BayaanQCFEngine.shared.cachedCGFont(page: targetPage, variant: variant) {
            activeCGFont = hit
            spinner.stopAnimating()
            setNeedsDisplay()
            onReady?(targetPage)
            return
        }
        activeCGFont = nil
        spinner.color = textColor
        spinner.startAnimating()
        setNeedsDisplay()

        BayaanQCFEngine.shared.loadCGFont(page: targetPage, variant: variant) { [weak self] font in
            guard let self, self.loadedVariantKey == key else { return }
            self.activeCGFont = font
            self.spinner.stopAnimating()
            self.setNeedsDisplay()
            if font != nil { self.onReady?(targetPage) }
        }
    }

    @objc private func handleTap(_ gr: UITapGestureRecognizer) {
        onTapEmpty?()
    }

    @objc private func handleLongPress(_ gr: UILongPressGestureRecognizer) {
        guard gr.state == .began else { return }
        let pt = gr.location(in: self)
        for pw in placedWords {
            if pt.y >= pw.yTop && pt.y <= pw.yTop + pw.height &&
               pt.x >= pw.x - pw.fontSize * 0.25 && pt.x <= pw.x + pw.width + pw.fontSize * 0.25 {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onLongPressVerse?(pw.word.surah, pw.word.ayah, pw.word.position)
                return
            }
        }
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(),
              let pageData = BayaanQCFEngine.shared.getPage(pageNumber),
              let cgFont = activeCGFont
        else { return }

        let qcfLineWidthRatio: CGFloat = 16200.0 / 17000.0
        let lineWidth = contentWidth * qcfLineWidthRatio
        let lineLeft = contentMarginLeft + (contentWidth - lineWidth) * 0.5
        let refCTFont = CTFontCreateWithGraphicsFont(cgFont, 1000.0, nil, nil)

        // 1. Measure glyph advances per word (CoreText font table lookup), then delegate
        //    ALL page font-sizing, justification, squeeze, RTL x-placement, and centering to Rust!
        var lineWordGlyphs: [[([CGGlyph], [CGFloat])]] = []
        var lineWordAdvancesEm: [[Float]] = []

        for line in pageData.lines {
            var wGlyphList: [([CGGlyph], [CGFloat])] = []
            var wAdvList: [Float] = []
            for w in line.words {
                let utf16 = Array(w.code.utf16)
                var gids = [CGGlyph](repeating: 0, count: utf16.count)
                CTFontGetGlyphsForCharacters(refCTFont, utf16, &gids, utf16.count)
                var advs = [CGSize](repeating: .zero, count: utf16.count)
                CTFontGetAdvancesForGlyphs(refCTFont, .horizontal, gids, &advs, utf16.count)
                let ems = advs.map { $0.width / 1000.0 }
                let wSum = ems.reduce(0, +)
                wGlyphList.append((gids, ems))
                wAdvList.append(Float(wSum))
            }
            lineWordGlyphs.append(wGlyphList)
            lineWordAdvancesEm.append(wAdvList)
        }

        // Pure-Rust layout calculation (`bayaan-mushaf::layout_qcf_page_em` 1:1 with QCFPageLayout.ts)
        let placedLines = layoutQcfPage(
            page: pageData.ffiPage,
            lineWordAdvancesEm: lineWordAdvancesEm,
            contentWidth: Float(contentWidth),
            contentHeight: Float(contentHeight),
            contentMarginLeft: Float(contentMarginLeft),
            paddingTop: Float(paddingTop),
            baseLineHeight: Float(baseLineHeight),
            centerOpeningPages: centerOpeningPages
        )

        var newPlaced: [PlacedWord] = []
        let host = BayaanCoreEngineHost.shared

        for placedLine in placedLines {
            let idx = Int(placedLine.lineIndex)
            guard idx >= 0, idx < pageData.lines.count else { continue }
            let line = pageData.lines[idx]
            let yTop = CGFloat(placedLine.yTop)
            let lineH = CGFloat(placedLine.height)

            if placedLine.lineType == .surahName {
                drawSurahBanner(ctx: ctx, surahNumber: Int(placedLine.surahNumber ?? UInt16(line.surahNumber)), yTop: yTop, lineHeight: lineH, xOrigin: lineLeft, width: lineWidth, host: host)
                continue
            }
            if placedLine.lineType == .basmallah {
                drawBasmala(ctx: ctx, yTop: yTop, lineHeight: lineH, centerX: lineLeft + lineWidth * 0.5, host: host)
                continue
            }

            let size = CGFloat(placedLine.fontSize)
            let baseline = CGFloat(placedLine.baseline)
            let drawFont = CTFontCreateWithGraphicsFont(cgFont, size, nil, nil)

            for (wIdx, word) in line.words.enumerated() {
                guard wIdx < placedLine.wordXs.count, wIdx < placedLine.wordWidths.count else { continue }
                let (gids, ems) = lineWordGlyphs[idx][wIdx]
                let wLeft = CGFloat(placedLine.wordXs[wIdx])
                let wWidth = CGFloat(placedLine.wordWidths[wIdx])

                // Build glyph positions right-to-left (reverse visual order matches QCFPageLayout.ts)
                var glyphs: [CGGlyph] = []
                var positions: [CGPoint] = []
                var gx = wLeft
                for k in stride(from: gids.count - 1, through: 0, by: -1) {
                    glyphs.append(gids[k])
                    positions.append(CGPoint(x: gx, y: 0))
                    gx += ems[k] * size
                }

                let vk = "\(word.surah):\(word.ayah)"
                if let bg = resolveHighlightColor(forVerse: vk) {
                    let pad = 0.06 * size
                    let pill = CGRect(x: wLeft - pad, y: yTop + 0.04 * lineH, width: wWidth + pad * 2, height: 0.92 * lineH)
                    ctx.saveGState()
                    ctx.setFillColor(bg.cgColor)
                    ctx.addPath(UIBezierPath(roundedRect: pill, cornerRadius: 4).cgPath)
                    ctx.fillPath()
                    ctx.restoreGState()
                }

                newPlaced.append(PlacedWord(word: word, lineIndex: idx, x: wLeft, width: wWidth, yTop: yTop, height: lineH, baseline: baseline, fontSize: size, glyphs: glyphs, positions: positions))

                // Draw word glyphs
                ctx.saveGState()
                ctx.setShouldSmoothFonts(false)
                ctx.translateBy(x: 0, y: baseline)
                ctx.scaleBy(x: 1, y: -1)
                ctx.setFillColor(textColor.cgColor)
                var gCopy = glyphs
                var pCopy = positions
                CTFontDrawGlyphs(drawFont, &gCopy, &pCopy, gCopy.count, ctx)
                // Simulated weight pass
                let sw: CGFloat = arabicTextWeight == "bold" ? max(0.45, size * 0.028) : (arabicTextWeight == "medium" ? max(0.25, size * 0.015) : 0)
                if sw > 0 {
                    var shifted = positions.map { CGPoint(x: $0.x + sw * 0.55, y: $0.y) }
                    CTFontDrawGlyphs(drawFont, &gCopy, &shifted, gCopy.count, ctx)
                }
                ctx.restoreGState()
            }
        }
        placedWords = newPlaced
    }

    private func resolveHighlightColor(forVerse vk: String) -> UIColor? {
        if selectedVerseKeys.contains(vk) {
            return textColor.withAlphaComponent(darkMode ? 0.15 : 0.18)
        }
        if activePlayingVerseKey == vk {
            return textColor.withAlphaComponent(darkMode ? 0.10 : 0.12)
        }
        return highlightsByVerse[vk]
    }

    private func drawSurahBanner(ctx: CGContext, surahNumber: Int, yTop: CGFloat, lineHeight: CGFloat, xOrigin: CGFloat, width: CGFloat, host: BayaanCoreEngineHost) {
        let centerX = xOrigin + width * 0.5
        let centerY = yTop + lineHeight * 0.5
        var scaledDivider = lineHeight
        if let probe = host.ctFont(filename: "quran-common.ttf", size: 100) {
            var ch = UniChar(0xE000)
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(probe, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(probe, .horizontal, &gid, &adv, 1)
                if adv.width > 0 { scaledDivider = 100.0 * (width / adv.width) }
                if let f = host.ctFont(filename: "quran-common.ttf", size: scaledDivider) {
                    let bbox = CTFontGetBoundingRectsForGlyphs(f, .horizontal, &gid, nil, 1)
                    ctx.saveGState()
                    ctx.translateBy(x: centerX, y: centerY)
                    ctx.scaleBy(x: 1, y: -0.85)
                    ctx.setFillColor(dividerColor.cgColor)
                    var pos = CGPoint(x: -(bbox.origin.x + bbox.width * 0.5), y: -(bbox.origin.y + bbox.height * 0.5))
                    CTFontDrawGlyphs(f, &gid, &pos, 1, ctx)
                    ctx.restoreGState()
                }
            }
        }
        if let scalar = BayaanSurahGlyphTable.qcfScalar(for: UInt16(max(1, min(114, surahNumber)))),
           let qcf = host.ctFont(filename: "surah-name-qcf.ttf", size: scaledDivider * 0.40) {
            var ch = UniChar(scalar.value)
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(qcf, &ch, &gid, 1), gid != 0 {
                let bbox = CTFontGetBoundingRectsForGlyphs(qcf, .horizontal, &gid, nil, 1)
                let layerRect = CGRect(x: xOrigin, y: yTop, width: width, height: lineHeight)
                ctx.saveGState()
                ctx.beginTransparencyLayer(in: layerRect, auxiliaryInfo: nil)
                ctx.saveGState()
                ctx.translateBy(x: centerX, y: centerY)
                ctx.scaleBy(x: 1, y: -1)
                var pos = CGPoint(x: -(bbox.origin.x + bbox.width * 0.5), y: -(bbox.origin.y + bbox.height * 0.5))
                CTFontDrawGlyphs(qcf, &gid, &pos, 1, ctx)
                ctx.restoreGState()
                ctx.setBlendMode(.sourceIn)
                ctx.setFillColor(textColor.cgColor)
                ctx.fill(layerRect)
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            }
        }
    }

    private func drawBasmala(ctx: CGContext, yTop: CGFloat, lineHeight: CGFloat, centerX: CGFloat, host: BayaanCoreEngineHost) {
        let basmSize = (contentWidth / 17000.0) * 1000.0 * 0.9
        guard let ct = host.ctFont(filename: "DigitalKhattFont.otf", size: basmSize) else { return }
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.baseWritingDirection = .rightToLeft
        let attr = NSAttributedString(
            string: "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ",
            attributes: [.font: ct, .foregroundColor: textColor, .paragraphStyle: para]
        )
        let sz = attr.size()
        attr.draw(in: CGRect(x: centerX - sz.width * 0.5, y: yTop + (lineHeight - sz.height) * 0.5, width: sz.width + 4, height: sz.height + 4))
    }
}

public final class BayaanQCFPageExpoView: ExpoView {
    let canvasView = BayaanQCFCanvasView()
    let onTapEmpty = EventDispatcher()
    let onLongPressVerse = EventDispatcher()
    let onPageReady = EventDispatcher()

    public required init(appContext: AppContext? = nil) {
        super.init(appContext: appContext)
        backgroundColor = .clear
        clipsToBounds = false
        addSubview(canvasView)
        canvasView.onTapEmpty = { [weak self] in self?.onTapEmpty([:]) }
        canvasView.onLongPressVerse = { [weak self] s, a, p in
            self?.onLongPressVerse(["surah": s, "ayah": a, "wordPosition": p, "verseKey": "\(s):\(a)"])
        }
        canvasView.onReady = { [weak self] p in
            self?.onPageReady(["pageNumber": p])
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        canvasView.frame = bounds
    }

    func setHighlightsJson(_ json: String?) {
        guard let json, !json.isEmpty,
              let data = json.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String]
        else {
            canvasView.highlightsByVerse = [:]
            return
        }
        var out: [String: UIColor] = [:]
        for (vk, hex) in dict {
            if let c = BayaanColorParser.parse(hex) {
                out[vk] = c
            }
        }
        canvasView.highlightsByVerse = out
    }
}
