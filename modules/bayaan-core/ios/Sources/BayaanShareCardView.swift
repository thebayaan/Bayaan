import CoreText
import Foundation
import SwiftUI
import UIKit

// MARK: - Pixel-Exact 1080px Verse Share Image Card Generator & 1:1 Share Sheet UI
// Exact match to `ShareContent.tsx`, `shareCardConstants.ts`, `ShareCardPreview.tsx`, & `buildShareCardParagraphs.ts`.

enum BayaanShareCardRenderer {
    static let cardWidth: CGFloat = 1080
    static let cardPadding: CGFloat = 60
    static let contentWidth: CGFloat = 960
    static let topExtraPadding: CGFloat = 50
    static let headerBottomGap: CGFloat = 40
    static let basmallahBottomGap: CGFloat = 12
    static let verseBottomGap: CGFloat = 30
    static let surahGap: CGFloat = 30
    static let bottomExtraPadding: CGFloat = 40
    static let verseFontSize: CGFloat = 48
    static let basmallahFontSize: CGFloat = 40.8 // 48 * 0.85
    static let watermarkFontSize: CGFloat = 22
    static let watermarkIconSize: CGFloat = 28

    struct SectionInput {
        let surahNumber: Int
        let arabicJoined: String
    }

    /// Renders a crisp 1080px-wide PNG UIImage matching RN `ShareCardPreview` 1:1.
    static func renderImage(
        sections: [SectionInput],
        isDarkMode: Bool,
        showBasmallah: Bool,
        showWatermark: Bool,
        rewayah: String,
        dkFontFilename: String = "DigitalKhattFont.otf"
    ) -> UIImage {
        let bgColor = isDarkMode
            ? UIColor(red: 5/255, green: 11/255, blue: 16/255, alpha: 1)    // #050b10
            : UIColor(red: 244/255, green: 243/255, blue: 236/255, alpha: 1) // #f4f3ec
        let textColor = isDarkMode
            ? UIColor(red: 232/255, green: 232/255, blue: 232/255, alpha: 1) // #e8e8e8
            : UIColor(red: 6/255, green: 21/255, blue: 28/255, alpha: 1)     // #06151C
        let secondaryColor = isDarkMode
            ? UIColor(red: 176/255, green: 176/255, blue: 176/255, alpha: 1) // #B0B0B0
            : UIColor(red: 5/255, green: 44/255, blue: 57/255, alpha: 1)     // #052c39

        let host = BayaanCoreEngineHost.shared
        let dkFont = (host.ctFont(filename: dkFontFilename, size: verseFontSize) as UIFont?)
            ?? UIFont.systemFont(ofSize: verseFontSize)
        let basmFont = (host.ctFont(filename: dkFontFilename, size: basmallahFontSize) as UIFont?)
            ?? UIFont.systemFont(ofSize: basmallahFontSize)
        let wmFont = UIFont(name: "Manrope-SemiBold", size: watermarkFontSize)
            ?? UIFont.systemFont(ofSize: watermarkFontSize, weight: .semibold)

        // Compute ornamental divider font size so `\uE000` spans exact `contentWidth` (960px)
        var dividerFontSize: CGFloat = verseFontSize * 1.8
        var dividerHeight: CGFloat = dividerFontSize * 0.9
        if let probe = host.ctFont(filename: "quran-common.ttf", size: 100) {
            var ch = UniChar(0xE000)
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(probe, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(probe, .horizontal, &gid, &adv, 1)
                if adv.width > 0 {
                    dividerFontSize = (contentWidth / adv.width) * 100.0
                    if let divCT = host.ctFont(filename: "quran-common.ttf", size: dividerFontSize) {
                        dividerHeight = CTFontGetAscent(divCT) + CTFontGetDescent(divCT)
                    }
                }
            }
        }
        let nameFontSize = dividerFontSize * 0.40

        // Paragraph style for RTL centered verses (1.8 line height)
        let versePara = NSMutableParagraphStyle()
        versePara.alignment = .center
        versePara.baseWritingDirection = .rightToLeft
        versePara.lineHeightMultiple = 1.45

        let basmPara = NSMutableParagraphStyle()
        basmPara.alignment = .center
        basmPara.baseWritingDirection = .rightToLeft

        // Measure total height first
        var y: CGFloat = cardPadding + topExtraPadding
        var measuredVerseAttrs: [NSAttributedString] = []
        var measuredVerseHeights: [CGFloat] = []
        var measuredBasmHeights: [CGFloat] = []

        for (idx, sec) in sections.enumerated() {
            if idx > 0 { y += surahGap }
            y += dividerHeight + headerBottomGap

            let needsBasm = showBasmallah && sec.surahNumber != 1 && sec.surahNumber != 9
            if needsBasm {
                let basmAttr = NSAttributedString(
                    string: "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ",
                    attributes: [.font: basmFont, .foregroundColor: textColor, .paragraphStyle: basmPara]
                )
                let rect = basmAttr.boundingRect(with: CGSize(width: contentWidth, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                let h = ceil(rect.height)
                measuredBasmHeights.append(h)
                y += h + basmallahBottomGap
            } else {
                measuredBasmHeights.append(0)
            }

            let vAttr = NSAttributedString(
                string: sec.arabicJoined,
                attributes: [.font: dkFont, .foregroundColor: textColor, .paragraphStyle: versePara]
            )
            let vRect = vAttr.boundingRect(with: CGSize(width: contentWidth, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            let vh = ceil(vRect.height) + 12
            measuredVerseAttrs.append(vAttr)
            measuredVerseHeights.append(vh)
            y += vh + verseBottomGap
        }

        let showRewayahLabel = rewayah != "hafs" && !rewayah.isEmpty
        if showRewayahLabel {
            y += 32
        }
        if showWatermark {
            y += max(watermarkIconSize, 32) + 8
        }
        let totalHeight = ceil(y + bottomExtraPadding + cardPadding)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: cardWidth, height: totalHeight), format: format)

        return renderer.image { rendererCtx in
            let ctx = rendererCtx.cgContext
            ctx.setFillColor(bgColor.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: cardWidth, height: totalHeight))

            var drawY: CGFloat = cardPadding + topExtraPadding

            for (idx, sec) in sections.enumerated() {
                if idx > 0 { drawY += surahGap }

                // 1. Ornamental Surah Divider (`quran-common.ttf` \uE000) + QCF Surah Name (`surah-name-qcf.ttf`)
                drawSurahBanner(
                    ctx: ctx,
                    surahNumber: sec.surahNumber,
                    yTop: drawY,
                    height: dividerHeight,
                    dividerSize: dividerFontSize,
                    nameSize: nameFontSize,
                    dividerColor: secondaryColor.cgColor,
                    nameColor: textColor.cgColor
                )
                drawY += dividerHeight + headerBottomGap

                // 2. Optional Basmallah
                let basmH = measuredBasmHeights[idx]
                if basmH > 0 {
                    let basmAttr = NSAttributedString(
                        string: "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ",
                        attributes: [.font: basmFont, .foregroundColor: textColor, .paragraphStyle: basmPara]
                    )
                    basmAttr.draw(in: CGRect(x: cardPadding, y: drawY, width: contentWidth, height: basmH + 8))
                    drawY += basmH + basmallahBottomGap
                }

                // 3. Verse text block
                let vh = measuredVerseHeights[idx]
                measuredVerseAttrs[idx].draw(in: CGRect(x: cardPadding, y: drawY, width: contentWidth, height: vh))
                drawY += vh + verseBottomGap
            }

            // 4. Optional Rewayah label
            if showRewayahLabel {
                let p = NSMutableParagraphStyle()
                p.alignment = .center
                let attr = NSAttributedString(
                    string: BayaanRewayahLabels.shortLabel(rewayah),
                    attributes: [.font: wmFont, .foregroundColor: secondaryColor, .paragraphStyle: p]
                )
                attr.draw(in: CGRect(x: cardPadding, y: drawY, width: contentWidth, height: 32))
                drawY += 32
            }

            // 5. Optional Starburst + "made with Bayaan" Watermark
            if showWatermark {
                let wmStr = NSAttributedString(
                    string: "made with Bayaan",
                    attributes: [.font: wmFont, .foregroundColor: secondaryColor]
                )
                let textSz = wmStr.size()
                let gap: CGFloat = 10
                let groupW = watermarkIconSize + gap + textSz.width
                let startX = (cardWidth - groupW) * 0.5
                let rowH = max(watermarkIconSize, textSz.height)

                drawStarburst(
                    ctx: ctx,
                    origin: CGPoint(x: startX, y: drawY + (rowH - watermarkIconSize) * 0.5),
                    size: watermarkIconSize,
                    color: secondaryColor.cgColor
                )
                wmStr.draw(at: CGPoint(x: startX + watermarkIconSize + gap, y: drawY + (rowH - textSz.height) * 0.5))
            }
        }
    }

    private static func drawSurahBanner(
        ctx: CGContext,
        surahNumber: Int,
        yTop: CGFloat,
        height: CGFloat,
        dividerSize: CGFloat,
        nameSize: CGFloat,
        dividerColor: CGColor,
        nameColor: CGColor
    ) {
        let host = BayaanCoreEngineHost.shared
        let centerX = cardWidth * 0.5
        let centerY = yTop + height * 0.5

        if let divFont = host.ctFont(filename: "quran-common.ttf", size: dividerSize) {
            var ch = UniChar(0xE000)
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(divFont, &ch, &gid, 1), gid != 0 {
                let bbox = CTFontGetBoundingRectsForGlyphs(divFont, .horizontal, &gid, nil, 1)
                ctx.saveGState()
                ctx.translateBy(x: centerX, y: centerY)
                ctx.scaleBy(x: 1.0, y: -0.85)
                ctx.setFillColor(dividerColor)
                var pos = CGPoint(x: -(bbox.origin.x + bbox.width * 0.5), y: -(bbox.origin.y + bbox.height * 0.5))
                CTFontDrawGlyphs(divFont, &gid, &pos, 1, ctx)
                ctx.restoreGState()
            }
        }

        if let scalar = BayaanSurahGlyphTable.qcfScalar(for: UInt16(max(1, min(114, surahNumber)))),
           let qcfFont = host.ctFont(filename: "surah-name-qcf.ttf", size: nameSize) {
            var ch = UniChar(scalar.value)
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(qcfFont, &ch, &gid, 1), gid != 0 {
                let bbox = CTFontGetBoundingRectsForGlyphs(qcfFont, .horizontal, &gid, nil, 1)
                let layerRect = CGRect(x: cardPadding, y: yTop - 10, width: contentWidth, height: height + 20)
                ctx.saveGState()
                ctx.beginTransparencyLayer(in: layerRect, auxiliaryInfo: nil)
                ctx.saveGState()
                ctx.translateBy(x: centerX, y: centerY)
                ctx.scaleBy(x: 1.0, y: -1.0)
                ctx.setFillColor(nameColor)
                var pos = CGPoint(x: -(bbox.origin.x + bbox.width * 0.5), y: -(bbox.origin.y + bbox.height * 0.5))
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

    /// Exact Bayaan Starburst logo (`1023 × 872` viewBox from `shareCardConstants.ts`).
    private static func drawStarburst(ctx: CGContext, origin: CGPoint, size: CGFloat, color: CGColor) {
        let scale = size / 1023.0
        let yOff = (size - 872.0 * scale) * 0.5
        let path = CGMutablePath()
        let pts: [(CGFloat, CGFloat)] = [
            (1023, 480.093), (671.123, 480.093), (996.615, 346.416), (972.669, 288.1),
            (641.861, 423.97), (892.693, 169.029), (847.815, 124.853), (604.737, 371.902),
            (739.646, 52.616), (681.644, 28.0892), (543.008, 356.172), (543.008, 0),
            (479.992, 0), (479.992, 351.951), (346.343, 26.3902), (288.039, 50.314),
            (423.88, 381.219), (168.993, 130.307), (124.827, 175.222), (371.823, 418.352),
            (52.6049, 283.414), (28.0833, 341.428), (356.096, 480.093), (0, 480.093),
            (0, 543.123), (436.346, 543.123), (381.139, 599.247), (238.064, 748.133),
            (282.943, 792.309), (418.263, 651.314), (479.992, 588.531), (479.992, 872),
            (543.008, 872), (543.008, 586.778), (599.12, 641.997), (747.975, 785.101),
            (792.141, 740.213), (651.177, 604.864), (588.407, 543.123), (1023, 543.123),
        ]
        if let first = pts.first {
            path.move(to: CGPoint(x: origin.x + first.0 * scale, y: origin.y + yOff + first.1 * scale))
            for p in pts.dropFirst() {
                path.addLine(to: CGPoint(x: origin.x + p.0 * scale, y: origin.y + yOff + p.1 * scale))
            }
            path.closeSubpath()
        }
        ctx.saveGState()
        ctx.setFillColor(color)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()
    }

    /// Presents the native iOS share sheet for the Mushaf page URL (top-right Share button 1:1).
    @MainActor
    static func shareMushafPageUrl(page: Int, isDarkMode: Bool) {
        let urlStr = isDarkMode
            ? "https://app.thebayaan.com/mushaf/\(page)"
            : "https://app.thebayaan.com/mushaf/\(page)?theme=light"
        guard let url = URL(string: urlStr) else { return }
        presentActivitySheet(items: [url])
    }

    @MainActor
    static func presentActivitySheet(items: [Any], onComplete: (() -> Void)? = nil) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        guard let presenter = top else { return }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.completionWithItemsHandler = { _, _, _, _ in onComplete?() }
        if let pop = vc.popoverPresentationController {
            pop.sourceView = presenter.view
            pop.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
        }
        presenter.present(vc, animated: true)
    }
}

// MARK: - 1:1 SwiftUI Verse Share View (Replaces basic text-only BayaanShareVerseView!)

@available(iOS 16.0, *)
struct BayaanRichShareVerseView: View {
    let surahNumber: Int
    let ayahNumber: Int
    let verseKeys: [String]
    let surahName: String
    let verseRefLabel: String
    let arabicText: String
    let translationText: String
    let theme: BayaanNativeSheetTheme
    let onDone: () -> Void

    @State private var showBasmallah: Bool = false
    @State private var showWatermark: Bool = true
    @State private var previewImage: UIImage? = nil
    @State private var isExporting: Bool = false

    private func buildSections() -> [BayaanShareCardRenderer.SectionInput] {
        let host = BayaanStudyDatabaseHost.shared
        var grouped: [(Int, [String])] = []
        for vk in verseKeys {
            let parts = vk.split(separator: ":")
            let s = parts.count >= 1 ? (Int(parts[0]) ?? surahNumber) : surahNumber
            let a = parts.count >= 2 ? (Int(parts[1]) ?? ayahNumber) : ayahNumber
            var text = host.getVerseArabicText(verseKey: vk, rewayah: theme.rewayah)
            let digits = Self.arabicIndic(a)
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let alreadyHasMarker = trimmed.contains("\u{06DD}") ||
                (trimmed.unicodeScalars.last.map { $0.value >= 0x0660 && $0.value <= 0x0669 } ?? false)
            if !alreadyHasMarker {
                text += " \u{06DD}\(digits)"
            }
            if let last = grouped.last, last.0 == s {
                grouped[grouped.count - 1].1.append(text)
            } else {
                grouped.append((s, [text]))
            }
        }
        if grouped.isEmpty {
            return [.init(surahNumber: surahNumber, arabicJoined: arabicText)]
        }
        return grouped.map { .init(surahNumber: $0.0, arabicJoined: $0.1.joined(separator: " ")) }
    }

    private func refreshPreview() {
        let secs = buildSections()
        let dark = theme.isDarkMode
        let basm = showBasmallah
        let wm = showWatermark
        let rew = theme.rewayah
        DispatchQueue.global(qos: .userInitiated).async {
            let img = BayaanShareCardRenderer.renderImage(
                sections: secs,
                isDarkMode: dark,
                showBasmallah: basm,
                showWatermark: wm,
                rewayah: rew
            )
            DispatchQueue.main.async {
                self.previewImage = img
            }
        }
    }

    var body: some View {
        VStack(spacing: bayaanMS(10)) {
            // Live Share Card Preview
            Group {
                if let img = previewImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                .stroke(theme.textColor.opacity(0.08), lineWidth: 0.5)
                        )
                        .frame(maxHeight: bayaanMS(300))
                } else {
                    RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                        .fill(theme.textColor.opacity(0.04))
                        .frame(height: bayaanMS(150))
                        .overlay(ProgressView().tint(theme.textColor))
                }
            }
            .padding(.bottom, bayaanMS(4))

            // 2 Toggles: Show Basmallah (default false), Show Watermark (default true)
            VStack(spacing: bayaanMS(4)) {
                HStack {
                    Text("Show Basmallah")
                        .font(theme.manropeMedium(14))
                        .foregroundStyle(theme.textColor)
                    Spacer()
                    Toggle("", isOn: $showBasmallah)
                        .labelsHidden()
                        .scaleEffect(0.85)
                }
                .padding(.vertical, bayaanMS(4))

                HStack {
                    Text("Show Watermark")
                        .font(theme.manropeMedium(14))
                        .foregroundStyle(theme.textColor)
                    Spacer()
                    Toggle("", isOn: $showWatermark)
                        .labelsHidden()
                        .scaleEffect(0.85)
                }
                .padding(.vertical, bayaanMS(4))
            }

            // 3 Action Buttons: Share as Image, Share as Text, Share Link
            VStack(spacing: bayaanMS(10)) {
                Button {
                    shareAsImage()
                } label: {
                    HStack(spacing: bayaanMS(8)) {
                        if isExporting {
                            ProgressView().scaleEffect(0.8).tint(theme.textColor)
                        } else {
                            Image(systemName: "photo")
                                .font(.system(size: bayaanMS(15)))
                        }
                        Text("Share as Image")
                            .font(theme.manropeSemiBold(15))
                    }
                    .foregroundStyle(theme.textColor)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, bayaanMS(13))
                    .background(
                        RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                            .fill(theme.textColor.opacity(0.08))
                            .overlay(
                                RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                    .stroke(theme.textColor.opacity(0.10), lineWidth: 1)
                            )
                    )
                }
                .buttonStyle(.plain)
                .disabled(isExporting)

                Button {
                    shareAsText()
                } label: {
                    HStack(spacing: bayaanMS(8)) {
                        Image(systemName: "textformat")
                            .font(.system(size: bayaanMS(15)))
                        Text("Share as Text")
                            .font(theme.manropeSemiBold(15))
                    }
                    .foregroundStyle(theme.textColor.opacity(0.75))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, bayaanMS(13))
                    .background(
                        RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                            .fill(theme.textColor.opacity(0.04))
                            .overlay(
                                RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                    .stroke(theme.textColor.opacity(0.06), lineWidth: 1)
                            )
                    )
                }
                .buttonStyle(.plain)

                Button {
                    shareLink()
                } label: {
                    HStack(spacing: bayaanMS(8)) {
                        Image(systemName: "link")
                            .font(.system(size: bayaanMS(15)))
                        Text("Share Link")
                            .font(theme.manropeSemiBold(15))
                    }
                    .foregroundStyle(theme.textColor.opacity(0.75))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, bayaanMS(13))
                    .background(
                        RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                            .fill(theme.textColor.opacity(0.04))
                            .overlay(
                                RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                    .stroke(theme.textColor.opacity(0.06), lineWidth: 1)
                            )
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .onAppear { refreshPreview() }
        .onChange(of: showBasmallah) { _ in refreshPreview() }
        .onChange(of: showWatermark) { _ in refreshPreview() }
    }

    private func shareAsImage() {
        isExporting = true
        let secs = buildSections()
        let dark = theme.isDarkMode
        let basm = showBasmallah
        let wm = showWatermark
        let rew = theme.rewayah
        DispatchQueue.global(qos: .userInitiated).async {
            let img = previewImage ?? BayaanShareCardRenderer.renderImage(
                sections: secs,
                isDarkMode: dark,
                showBasmallah: basm,
                showWatermark: wm,
                rewayah: rew
            )
            let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("bayaan-share.png")
            try? img.pngData()?.write(to: tmpURL)
            DispatchQueue.main.async {
                self.isExporting = false
                BayaanShareCardRenderer.presentActivitySheet(items: [tmpURL]) {
                    self.onDone()
                }
            }
        }
    }

    private func shareAsText() {
        var parts: [String] = []
        if !arabicText.isEmpty { parts.append(arabicText) }
        if !translationText.isEmpty { parts.append(translationText) }
        let rewSuffix = theme.rewayah != "hafs" ? " · \(BayaanRewayahLabels.shortLabel(theme.rewayah))" : ""
        parts.append("-- Quran \(surahName) \(verseRefLabel)\(rewSuffix)")
        BayaanShareCardRenderer.presentActivitySheet(items: [parts.joined(separator: "\n\n")]) {
            onDone()
        }
    }

    private func shareLink() {
        var comps = URLComponents(string: "https://app.thebayaan.com/quran/\(surahNumber)/\(ayahNumber)")!
        var items: [URLQueryItem] = []
        if !theme.isDarkMode { items.append(URLQueryItem(name: "theme", value: "light")) }
        if theme.rewayah != "hafs" { items.append(URLQueryItem(name: "rewayah", value: theme.rewayah)) }
        if !items.isEmpty { comps.queryItems = items }
        if let url = comps.url {
            BayaanShareCardRenderer.presentActivitySheet(items: [url]) {
                onDone()
            }
        }
    }

    private static func arabicIndic(_ n: Int) -> String {
        let digits: [Character] = ["٠", "١", "٢", "٣", "٤", "٥", "٦", "٧", "٨", "٩"]
        return String(String(n).map { ch in
            if let d = ch.wholeNumberValue, d >= 0 && d <= 9 { return digits[d] }
            return ch
        })
    }
}
