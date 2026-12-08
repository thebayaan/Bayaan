import CoreText
import SwiftUI
import UIKit

// MARK: - Font Registration & Scale Helper (1:1 Match to RN moderateScale & expo-font)

enum BayaanFontRegistry {
    private static var didRegister = false
    private static let lock = NSLock()

    static func ensureRegistered() {
        lock.lock()
        defer { lock.unlock() }
        guard !didRegister else { return }
        didRegister = true

        let fm = FileManager.default
        let roots: [URL] = [
            Bundle.main.bundleURL.appendingPathComponent("assets/assets/fonts"),
            Bundle.main.bundleURL.appendingPathComponent("BayaanCoreData.bundle/bayaan_core_data/fonts"),
        ]
        for dir in roots {
            guard let files = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }
            for file in files {
                let ext = file.pathExtension.lowercased()
                if ext == "ttf" || ext == "otf" {
                    CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
                }
            }
        }
    }

    static func font(named name: String, size: CGFloat, fallbackWeight: Font.Weight = .regular) -> Font {
        ensureRegistered()
        if UIFont(name: name, size: size) != nil {
            return .custom(name, size: size)
        }
        return .system(size: size, weight: fallbackWeight)
    }

    static func uiFont(named name: String, size: CGFloat, fallbackWeight: UIFont.Weight = .regular) -> UIFont {
        ensureRegistered()
        if let f = UIFont(name: name, size: size) {
            return f
        }
        return .systemFont(ofSize: size, weight: fallbackWeight)
    }
}

/// Exact port of `moderateScale(size, factor = 0.5)` from `utils/scale.ts`.
func bayaanMS(_ size: CGFloat, factor: CGFloat = 0.5) -> CGFloat {
    let screenWidth = UIScreen.main.bounds.width
    let base = min(screenWidth, 430)
    let scaled = (base / 375.0) * size
    return size + (scaled - size) * factor
}

// MARK: - Shared Native Sheet Theme (1:1 Bayaan RN Color & Typography Tokens)

struct BayaanNativeSheetTheme {
    let isDarkMode: Bool
    let textColor: Color
    let textSecondary: Color
    let textTertiary: Color
    let borderColor: Color
    let backgroundColor: Color
    let cardColor: Color
    let accentColor: Color
    let textUIColor: UIColor
    let backgroundUIColor: UIColor
    let accentUIColor: UIColor
    let dkFontName: String
    let arabicFontSize: CGFloat
    let rewayah: String
    let wbwShowTranslation: Bool
    let wbwShowTransliteration: Bool
    let selectedTranslationId: String

    // Exact RN surface & border tokens
    var subtle: Color { textColor.opacity(0.04) }
    var subtleBorder: Color { textColor.opacity(0.06) }
    var hairline: Color { textColor.opacity(0.08) }
    var subtlePill: Color { textColor.opacity(0.08) }
    var secondary80: Color { textSecondary.opacity(0.80) }
    var secondary85: Color { textSecondary.opacity(0.85) }

    /// Exact `VerseActionsSheet.tsx` `styles.card`:
    /// `isDarkMode ? rgba(255,255,255,0.07) : Color(theme.colors.text).alpha(0.05)`
    var groupedCardFill: Color {
        isDarkMode ? Color.white.opacity(0.07) : textColor.opacity(0.05)
    }

    /// Exact `groupedSeparatorColor(theme)` from `SettingsList.tsx`:
    /// `Color(theme.colors.text).alpha(0.14)`
    var groupedSeparator: Color {
        textColor.opacity(0.14)
    }

    /// Exact `REWAYAH_DIFF_BACKGROUND` from `constants/tajweedColors.ts`
    static let rewayahDiffBar = Color(red: 0.85, green: 0.65, blue: 0.13)

    /// Exact port of `readableAccent(theme)` from `utils/themeUtils.ts` (WCAG AA 4.5:1)
    var readableAccent: Color {
        Color(Self.computeReadableAccent(accent: accentUIColor, text: textUIColor, background: backgroundUIColor))
    }

    // Typography helpers (exact Manrope, Scheherazade New, Uthmani, SurahNames, Digital Khatt)
    func manropeRegular(_ size: CGFloat) -> Font {
        BayaanFontRegistry.font(named: "Manrope-Regular", size: bayaanMS(size), fallbackWeight: .regular)
    }

    func manropeMedium(_ size: CGFloat) -> Font {
        BayaanFontRegistry.font(named: "Manrope-Medium", size: bayaanMS(size), fallbackWeight: .medium)
    }

    func manropeSemiBold(_ size: CGFloat) -> Font {
        BayaanFontRegistry.font(named: "Manrope-SemiBold", size: bayaanMS(size), fallbackWeight: .semibold)
    }

    func manropeBold(_ size: CGFloat) -> Font {
        BayaanFontRegistry.font(named: "Manrope-Bold", size: bayaanMS(size), fallbackWeight: .bold)
    }

    func scheherazade(_ size: CGFloat, bold: Bool = false) -> Font {
        BayaanFontRegistry.font(
            named: bold ? "ScheherazadeNew-SemiBold" : "ScheherazadeNew-Regular",
            size: bayaanMS(size),
            fallbackWeight: bold ? .semibold : .regular
        )
    }

    func surahGlyphFont(_ size: CGFloat) -> Font {
        BayaanFontRegistry.font(named: "icomoon", size: bayaanMS(size), fallbackWeight: .regular)
    }

    func uthmani(_ size: CGFloat) -> Font {
        BayaanFontRegistry.font(named: "KFGQPCUthmanicScriptHAFS", size: bayaanMS(size), fallbackWeight: .regular)
    }

    func quranWord(_ size: CGFloat) -> Font {
        BayaanFontRegistry.font(named: dkFontName, size: size, fallbackWeight: .regular)
    }

    // Back-compat convenience aliases
    func uiText(_ size: CGFloat, semibold: Bool = false) -> Font {
        semibold ? manropeSemiBold(size) : manropeRegular(size)
    }

    func arabicProse(_ size: CGFloat, semibold: Bool = false) -> Font {
        scheherazade(size, bold: semibold)
    }

    private static func computeReadableAccent(accent: UIColor, text: UIColor, background: UIColor) -> UIColor {
        func rgba(_ c: UIColor) -> (CGFloat, CGFloat, CGFloat) {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            c.getRed(&r, green: &g, blue: &b, alpha: &a)
            return (r, g, b)
        }
        func luminance(_ c: (CGFloat, CGFloat, CGFloat)) -> CGFloat {
            func lin(_ v: CGFloat) -> CGFloat {
                v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * lin(c.0) + 0.7152 * lin(c.1) + 0.0722 * lin(c.2)
        }
        func contrast(_ c1: (CGFloat, CGFloat, CGFloat), _ c2: (CGFloat, CGFloat, CGFloat)) -> CGFloat {
            let l1 = luminance(c1)
            let l2 = luminance(c2)
            return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
        }
        let a = rgba(accent)
        let t = rgba(text)
        let bg = rgba(background)
        if contrast(a, bg) >= 4.5 { return accent }
        for step in 1..<20 {
            let f = CGFloat(step) / 20.0
            let mixed = (a.0 + (t.0 - a.0) * f, a.1 + (t.1 - a.1) * f, a.2 + (t.2 - a.2) * f)
            if contrast(mixed, bg) >= 4.5 {
                return UIColor(red: mixed.0, green: mixed.1, blue: mixed.2, alpha: 1)
            }
        }
        return text
    }
}

// MARK: - Exact Bayaan Vector Icons (Literal SwiftUI Port of components/Icons.tsx)

enum BayaanIcons {
    /// Makkah Kaaba badge icon (for SurahItem revelation pill)
    struct Makkah: View {
        let size: CGFloat
        let color: Color
        var body: some View {
            Canvas { ctx, sz in
                let sx = sz.width / 24.0
                let sy = sz.height / 24.0
                // Top diamond roof
                var top = Path()
                top.move(to: CGPoint(x: 12 * sx, y: 5.2 * sy))
                top.addLine(to: CGPoint(x: 18.8 * sx, y: 7.9 * sy))
                top.addLine(to: CGPoint(x: 12 * sx, y: 10.6 * sy))
                top.addLine(to: CGPoint(x: 5.2 * sx, y: 7.9 * sy))
                top.closeSubpath()
                ctx.fill(top, with: .color(color))

                // Lower cube body
                var bodyPath = Path()
                bodyPath.move(to: CGPoint(x: 5.2 * sx, y: 9.8 * sy))
                bodyPath.addLine(to: CGPoint(x: 12 * sx, y: 12.6 * sy))
                bodyPath.addLine(to: CGPoint(x: 18.8 * sx, y: 9.8 * sy))
                bodyPath.addLine(to: CGPoint(x: 18.8 * sx, y: 16.5 * sy))
                bodyPath.addLine(to: CGPoint(x: 12 * sx, y: 19.6 * sy))
                bodyPath.addLine(to: CGPoint(x: 5.2 * sx, y: 16.5 * sy))
                bodyPath.closeSubpath()
                ctx.fill(bodyPath, with: .color(color))

                // Kiswah gold band cutout
                var band = Path()
                band.move(to: CGPoint(x: 5.2 * sx, y: 11.1 * sy))
                band.addLine(to: CGPoint(x: 12 * sx, y: 13.8 * sy))
                band.addLine(to: CGPoint(x: 18.8 * sx, y: 11.1 * sy))
                ctx.stroke(band, with: .color(Color.white.opacity(0.65)), lineWidth: max(0.8, 1.1 * sx))
            }
            .frame(width: size, height: size)
        }
    }

    /// Madinah Green Dome icon (for SurahItem revelation pill)
    struct Madinah: View {
        let size: CGFloat
        let color: Color
        var body: some View {
            Canvas { ctx, sz in
                let sx = sz.width / 24.0
                let sy = sz.height / 24.0
                // Dome silhouette
                var dome = Path()
                dome.move(to: CGPoint(x: 12 * sx, y: 5.0 * sy))
                dome.addCurve(
                    to: CGPoint(x: 18.4 * sx, y: 15.8 * sy),
                    control1: CGPoint(x: 15.5 * sx, y: 8.6 * sy),
                    control2: CGPoint(x: 18.6 * sx, y: 11.8 * sy)
                )
                dome.addLine(to: CGPoint(x: 18.8 * sx, y: 17.5 * sy))
                dome.addLine(to: CGPoint(x: 18.8 * sx, y: 19.2 * sy))
                dome.addLine(to: CGPoint(x: 5.2 * sx, y: 19.2 * sy))
                dome.addLine(to: CGPoint(x: 5.2 * sx, y: 17.5 * sy))
                dome.addLine(to: CGPoint(x: 5.6 * sx, y: 15.8 * sy))
                dome.addCurve(
                    to: CGPoint(x: 12 * sx, y: 5.0 * sy),
                    control1: CGPoint(x: 5.4 * sx, y: 11.8 * sy),
                    control2: CGPoint(x: 8.5 * sx, y: 8.6 * sy)
                )
                dome.closeSubpath()
                ctx.fill(dome, with: .color(color))

                // Finial spire
                var spire = Path()
                spire.move(to: CGPoint(x: 12 * sx, y: 3.6 * sy))
                spire.addLine(to: CGPoint(x: 12 * sx, y: 6.0 * sy))
                ctx.stroke(spire, with: .color(color), style: StrokeStyle(lineWidth: max(1.0, 1.3 * sx), lineCap: .round))
            }
            .frame(width: size, height: size)
        }
    }

    /// Tafseer — Stacked Volumes (`StackedVolumesIcon`)
    struct StackedVolumes: View {
        let size: CGFloat
        let color: Color
        var body: some View {
            Canvas { ctx, sz in
                let s = sz.width / 24.0
                ctx.stroke(Path(roundedRect: CGRect(x: 2*s, y: 4*s, width: 13*s, height: 17*s), cornerRadius: 1.5*s), with: .color(color.opacity(0.35)), lineWidth: 1.2*s)
                ctx.stroke(Path(roundedRect: CGRect(x: 5*s, y: 2.5*s, width: 13*s, height: 17*s), cornerRadius: 1.5*s), with: .color(color.opacity(0.60)), lineWidth: 1.2*s)
                ctx.stroke(Path(roundedRect: CGRect(x: 8*s, y: 1*s, width: 13*s, height: 17*s), cornerRadius: 1.5*s), with: .color(color), lineWidth: 1.3*s)
            }
            .frame(width: size, height: size)
        }
    }

    /// Add Note — Page + Quill (`PageQuillIcon`)
    struct PageQuill: View {
        let size: CGFloat
        let color: Color
        var body: some View {
            Canvas { ctx, sz in
                let s = sz.width / 24.0
                ctx.stroke(Path(roundedRect: CGRect(x: 3*s, y: 2*s, width: 14*s, height: 20*s), cornerRadius: 1.5*s), with: .color(color), lineWidth: 1.3*s)
                for (y, x2) in [(6.0, 14.0), (8.5, 14.0), (11.0, 12.0)] {
                    var line = Path()
                    line.move(to: CGPoint(x: 6*s, y: y*s))
                    line.addLine(to: CGPoint(x: x2*s, y: y*s))
                    ctx.stroke(line, with: .color(color.opacity(0.4)), style: StrokeStyle(lineWidth: 0.9*s, lineCap: .round))
                }
                var quill = Path()
                quill.move(to: CGPoint(x: 21*s, y: 2*s))
                quill.addCurve(to: CGPoint(x: 14*s, y: 15*s), control1: CGPoint(x: 18*s, y: 5*s), control2: CGPoint(x: 15*s, y: 11*s))
                quill.addLine(to: CGPoint(x: 15*s, y: 15.5*s))
                quill.addCurve(to: CGPoint(x: 21*s, y: 2*s), control1: CGPoint(x: 17*s, y: 12*s), control2: CGPoint(x: 21*s, y: 5*s))
                quill.closeSubpath()
                ctx.fill(quill, with: .color(color.opacity(0.15)))
                ctx.stroke(quill, with: .color(color), lineWidth: 1.2*s)

                var nib = Path()
                nib.move(to: CGPoint(x: 14*s, y: 15*s))
                nib.addLine(to: CGPoint(x: 13*s, y: 19*s))
                nib.addLine(to: CGPoint(x: 15*s, y: 15.5*s))
                ctx.stroke(nib, with: .color(color), style: StrokeStyle(lineWidth: 1.2*s, lineCap: .round, lineJoin: .round))
            }
            .frame(width: size, height: size)
        }
    }

    /// Highlight — Text Highlight Bar (`HighlightIcon`)
    struct Highlight: View {
        let size: CGFloat
        let color: Color
        var body: some View {
            Canvas { ctx, sz in
                let s = sz.width / 24.0
                let bar = Path(roundedRect: CGRect(x: 4*s, y: 8*s, width: 16*s, height: 6*s), cornerRadius: 1.5*s)
                ctx.fill(bar, with: .color(color.opacity(0.35)))
                ctx.stroke(bar, with: .color(color.opacity(0.35)), lineWidth: 1.5*s)
                let ticks: [(CGFloat, CGFloat, CGFloat)] = [
                    (6, 5, 8), (10, 6, 8), (14, 5.5, 8), (18, 6.5, 8),
                    (6, 14, 18), (10, 14, 17), (14, 14, 18), (18, 14, 16.5),
                ]
                for (x, y1, y2) in ticks {
                    var p = Path()
                    p.move(to: CGPoint(x: x*s, y: y1*s))
                    p.addLine(to: CGPoint(x: x*s, y: y2*s))
                    ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 1.5*s, lineCap: .round))
                }
            }
            .frame(width: size, height: size)
        }
    }

    /// Theme — Grouped Lines (`GroupedLinesIcon`)
    struct GroupedLines: View {
        let size: CGFloat
        let color: Color
        var body: some View {
            Canvas { ctx, sz in
                let s = sz.width / 24.0
                ctx.fill(Path(roundedRect: CGRect(x: 3*s, y: 2*s, width: 3*s, height: 8*s), cornerRadius: 1.5*s), with: .color(color.opacity(0.18)))
                ctx.fill(Path(roundedRect: CGRect(x: 3*s, y: 14*s, width: 3*s, height: 8*s), cornerRadius: 1.5*s), with: .color(color.opacity(0.18)))
                for (y, x2) in [(4.0, 20.0), (8.0, 17.0), (16.0, 20.0), (20.0, 15.0)] {
                    var p = Path()
                    p.move(to: CGPoint(x: 9*s, y: y*s))
                    p.addLine(to: CGPoint(x: x2*s, y: y*s))
                    ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 1.5*s, lineCap: .round))
                }
            }
            .frame(width: size, height: size)
        }
    }

    /// Word by Word — Breakdown (`BreakdownIcon`)
    struct Breakdown: View {
        let size: CGFloat
        let color: Color
        var body: some View {
            Canvas { ctx, sz in
                let s = sz.width / 24.0
                ctx.stroke(Path(roundedRect: CGRect(x: 3*s, y: 2*s, width: 18*s, height: 6*s), cornerRadius: 2*s), with: .color(color), lineWidth: 1.4*s)
                var topLine = Path()
                topLine.move(to: CGPoint(x: 7*s, y: 5*s))
                topLine.addLine(to: CGPoint(x: 17*s, y: 5*s))
                ctx.stroke(topLine, with: .color(color), style: StrokeStyle(lineWidth: 1.5*s, lineCap: .round))
                for x in [8.0, 12.0, 16.0] {
                    var stem = Path()
                    stem.move(to: CGPoint(x: x*s, y: 8*s))
                    stem.addLine(to: CGPoint(x: x*s, y: 11*s))
                    ctx.stroke(stem, with: .color(color.opacity(0.4)), lineWidth: 1.2*s)
                }
                for x in [2.0, 9.25, 16.5] {
                    let r = Path(roundedRect: CGRect(x: x*s, y: 11*s, width: 5.5*s, height: 5*s), cornerRadius: 1.5*s)
                    ctx.fill(r, with: .color(color.opacity(0.10)))
                    ctx.stroke(r, with: .color(color), lineWidth: 1.2*s)
                }
                for (x1, x2) in [(3.0, 6.5), (10.25, 13.75), (17.5, 21.0)] {
                    var u = Path()
                    u.move(to: CGPoint(x: x1*s, y: 19*s))
                    u.addLine(to: CGPoint(x: x2*s, y: 19*s))
                    ctx.stroke(u, with: .color(color.opacity(0.4)), style: StrokeStyle(lineWidth: 1.1*s, lineCap: .round))
                }
            }
            .frame(width: size, height: size)
        }
    }

    /// Similar Verses — Mirror Waves (`MirrorWavesIcon`)
    struct MirrorWaves: View {
        let size: CGFloat
        let color: Color
        var body: some View {
            Canvas { ctx, sz in
                let s = sz.width / 24.0
                var left = Path()
                left.move(to: CGPoint(x: 10*s, y: 4*s))
                left.addLine(to: CGPoint(x: 4*s, y: 8*s))
                left.addLine(to: CGPoint(x: 10*s, y: 12*s))
                left.addLine(to: CGPoint(x: 4*s, y: 16*s))
                left.addLine(to: CGPoint(x: 10*s, y: 20*s))
                ctx.stroke(left, with: .color(color), style: StrokeStyle(lineWidth: 1.3*s, lineCap: .round, lineJoin: .round))

                var right = Path()
                right.move(to: CGPoint(x: 14*s, y: 4*s))
                right.addLine(to: CGPoint(x: 20*s, y: 8*s))
                right.addLine(to: CGPoint(x: 14*s, y: 12*s))
                right.addLine(to: CGPoint(x: 20*s, y: 16*s))
                right.addLine(to: CGPoint(x: 14*s, y: 20*s))
                ctx.stroke(right, with: .color(color), style: StrokeStyle(lineWidth: 1.3*s, lineCap: .round, lineJoin: .round))
            }
            .frame(width: size, height: size)
        }
    }

    /// Copy (`CopyIcon`)
    struct Copy: View {
        let size: CGFloat
        let color: Color
        var body: some View {
            Canvas { ctx, sz in
                let s = sz.width / 24.0
                ctx.stroke(Path(roundedRect: CGRect(x: 2*s, y: 6*s, width: 13*s, height: 15*s), cornerRadius: 2*s), with: .color(color.opacity(0.35)), lineWidth: 1.2*s)
                ctx.stroke(Path(roundedRect: CGRect(x: 7*s, y: 3*s, width: 13*s, height: 15*s), cornerRadius: 2*s), with: .color(color), lineWidth: 1.3*s)
            }
            .frame(width: size, height: size)
        }
    }

    /// Share (`ShareIcon`)
    struct Share: View {
        let size: CGFloat
        let color: Color
        var body: some View {
            Canvas { ctx, sz in
                let s = sz.width / 24.0
                var stem = Path()
                stem.move(to: CGPoint(x: 12*s, y: 3*s))
                stem.addLine(to: CGPoint(x: 12*s, y: 15*s))
                ctx.stroke(stem, with: .color(color), style: StrokeStyle(lineWidth: 1.4*s, lineCap: .round))

                var head = Path()
                head.move(to: CGPoint(x: 8*s, y: 7*s))
                head.addLine(to: CGPoint(x: 12*s, y: 3*s))
                head.addLine(to: CGPoint(x: 16*s, y: 7*s))
                ctx.stroke(head, with: .color(color), style: StrokeStyle(lineWidth: 1.3*s, lineCap: .round, lineJoin: .round))

                var tray = Path()
                tray.move(to: CGPoint(x: 5*s, y: 12*s))
                tray.addLine(to: CGPoint(x: 5*s, y: 19*s))
                tray.addQuadCurve(to: CGPoint(x: 6*s, y: 20*s), control: CGPoint(x: 5*s, y: 20*s))
                tray.addLine(to: CGPoint(x: 18*s, y: 20*s))
                tray.addQuadCurve(to: CGPoint(x: 19*s, y: 19*s), control: CGPoint(x: 19*s, y: 20*s))
                tray.addLine(to: CGPoint(x: 19*s, y: 12*s))
                ctx.stroke(tray, with: .color(color), style: StrokeStyle(lineWidth: 1.3*s, lineCap: .round))
            }
            .frame(width: size, height: size)
        }
    }
}

// MARK: - Exact Surah Glyph Map & Juz Table (1:1 Port of utils/surahGlyphMap.ts & data/juzData.ts)

enum BayaanSurahGlyphs {
    static let map: [Int: String] = [
        114: "\u{E972}", 113: "\u{E971}", 112: "\u{E970}", 111: "\u{E96F}", 110: "\u{E96E}",
        109: "\u{E96D}", 108: "\u{E96C}", 107: "\u{E96B}", 106: "\u{E96A}", 105: "\u{E969}",
        104: "\u{E968}", 103: "\u{E967}", 102: "\u{E966}", 101: "\u{E965}", 100: "\u{E964}",
        99: "\u{E963}",  98: "\u{E962}",  97: "\u{E961}",  96: "\u{E960}",  95: "\u{E95F}",
        94: "\u{E95E}",  93: "\u{E95D}",  92: "\u{E95C}",  91: "\u{E95B}",  90: "\u{E95A}",
        89: "\u{E959}",  88: "\u{E958}",  87: "\u{E957}",  86: "\u{E956}",  85: "\u{E955}",
        84: "\u{E954}",  83: "\u{E953}",  82: "\u{E940}",  81: "\u{E93F}",  80: "\u{E93E}",
        79: "\u{E93D}",  78: "\u{E952}",  77: "\u{E951}",  76: "\u{E950}",  75: "\u{E94F}",
        74: "\u{E94E}",  73: "\u{E94D}",  72: "\u{E94C}",  71: "\u{E94B}",  70: "\u{E94A}",
        69: "\u{E949}",  68: "\u{E948}",  67: "\u{E947}",  66: "\u{E946}",  65: "\u{E945}",
        64: "\u{E944}",  63: "\u{E943}",  62: "\u{E942}",  61: "\u{E941}",  60: "\u{E901}",
        59: "\u{E900}",  58: "\u{E93C}",  57: "\u{E93B}",  56: "\u{E93A}",  55: "\u{E939}",
        54: "\u{E938}",  53: "\u{E937}",  52: "\u{E936}",  51: "\u{E935}",  50: "\u{E934}",
        49: "\u{E933}",  48: "\u{E902}",  47: "\u{E932}",  46: "\u{E92D}",  45: "\u{E92C}",
        44: "\u{E92B}",  43: "\u{E92A}",  42: "\u{E929}",  41: "\u{E928}",  40: "\u{E927}",
        39: "\u{E90A}",  38: "\u{E909}",  37: "\u{E931}",  36: "\u{E930}",  35: "\u{E92F}",
        34: "\u{E92E}",  33: "\u{E926}",  32: "\u{E925}",  31: "\u{E924}",  30: "\u{E923}",
        29: "\u{E922}",  28: "\u{E921}",  27: "\u{E920}",  26: "\u{E91F}",  25: "\u{E91E}",
        24: "\u{E91D}",  23: "\u{E91C}",  22: "\u{E91B}",  21: "\u{E91A}",  20: "\u{E919}",
        19: "\u{E918}",  18: "\u{E917}",  17: "\u{E916}",  16: "\u{E915}",  15: "\u{E914}",
        14: "\u{E913}",  13: "\u{E912}",  12: "\u{E911}",  11: "\u{E910}",  10: "\u{E90F}",
        9: "\u{E90E}",   8: "\u{E90D}",   7: "\u{E90C}",   6: "\u{E90B}",   5: "\u{E908}",
        4: "\u{E907}",   3: "\u{E906}",   2: "\u{E905}",   1: "\u{E904}",
    ]

    static func glyph(for surahId: Int) -> String {
        map[surahId] ?? ""
    }

    static let surahToJuz: [Int: Int] = [
        1: 1, 2: 1, 3: 3, 4: 4, 5: 6, 6: 7, 7: 8, 8: 9, 9: 10,
        10: 11, 11: 11, 12: 12, 13: 13, 14: 13, 15: 14, 16: 14, 17: 15, 18: 15,
        19: 16, 20: 16, 21: 17, 22: 17, 23: 18, 24: 18, 25: 18, 26: 19, 27: 19,
        28: 20, 29: 20, 30: 21, 31: 21, 32: 21, 33: 21, 34: 22, 35: 22, 36: 22,
        37: 23, 38: 23, 39: 23, 40: 24, 41: 24, 42: 25, 43: 25, 44: 25, 45: 25,
        46: 26, 47: 26, 48: 26, 49: 26, 50: 26, 51: 26, 52: 27, 53: 27, 54: 27,
        55: 27, 56: 27, 57: 27, 58: 28, 59: 28, 60: 28, 61: 28, 62: 28, 63: 28,
        64: 28, 65: 28, 66: 28, 67: 29, 68: 29, 69: 29, 70: 29, 71: 29, 72: 29,
        73: 29, 74: 29, 75: 29, 76: 29, 77: 29,
    ]

    static func juzForSurah(_ surahId: Int) -> Int {
        if surahId >= 78 { return 30 }
        return surahToJuz[surahId] ?? 1
    }

    static func juzName(_ juz: Int) -> String {
        juz == 30 ? "Juz 'Amma" : "Juz \(juz)"
    }
}

// MARK: - Pure SwiftUI RTL Wrapping Flow Layout

@available(iOS 16.0, *)
struct BayaanRTLFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 340
        let rows = computeRows(maxWidth: maxW, subviews: subviews)
        let totalH = rows.reduce(CGFloat(0)) { $0 + $1.height }
            + max(0, CGFloat(rows.count - 1)) * verticalSpacing
        return CGSize(width: maxW, height: totalH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = computeRows(maxWidth: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var xRight = bounds.maxX
            for item in row.items {
                let sz = item.size
                let itemY = y + (row.height - sz.height) * 0.5
                item.subview.place(
                    at: CGPoint(x: xRight - sz.width, y: itemY),
                    proposal: ProposedViewSize(sz)
                )
                xRight -= (sz.width + horizontalSpacing)
            }
            y += row.height + verticalSpacing
        }
    }

    private struct RowItem {
        let subview: LayoutSubview
        let size: CGSize
    }

    private struct Row {
        var items: [RowItem] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for sub in subviews {
            let sz = sub.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            let needed = current.items.isEmpty ? sz.width : (current.width + horizontalSpacing + sz.width)
            if needed > maxWidth && !current.items.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.items.append(RowItem(subview: sub, size: sz))
            current.width = current.items.count == 1 ? sz.width : (current.width + horizontalSpacing + sz.width)
            current.height = max(current.height, sz.height)
        }
        if !current.items.isEmpty {
            rows.append(current)
        }
        return rows
    }
}

// MARK: - 1:1 Native SwiftUI Word Study Screen (Literal Translation of WordStudyContent.tsx & WordCard.tsx)

@available(iOS 16.0, *)
struct BayaanWordStudyView: View {
    let verseKeys: [String]
    let initialWordKey: String?
    let theme: BayaanNativeSheetTheme
    let onOpenRootSearch: (String, String?) -> Void
    let onJumpToVerse: (String, Int, [Int]) -> Void

    @StateObject private var audioPlayer = BayaanWordAudioPlayer.shared

    private enum StudyTab: String, CaseIterable {
        case words = "Words"
        case books = "I'rab books"
    }

    @State private var activeTab: StudyTab = .words
    @State private var allWords: [BayaanStudyWordItem] = []
    @State private var selectedWordIndex: Int = 0
    @State private var showAllWords: Bool = false
    @State private var isLoading: Bool = true

    @State private var gharibByVerse: [String: [BayaanGharibEntry]] = [:]
    @State private var rasmByVerse: [String: [BayaanWordRasm]] = [:]
    @State private var readingsCache: [String: BayaanWordReadings?] = [:]
    @State private var bookPassages: [BayaanIrabBookPassage] = []
    @State private var booksLoaded: Bool = false
    @State private var expandedPassages: Set<String> = []
    @State private var expandedGharib: Set<String> = []

    // Collapsible states matching WordCard.tsx defaults (I'rab & Morphology open; Morphology More closed)
    @State private var expandIrab: Bool = true
    @State private var expandMorphology: Bool = true
    @State private var expandMorphologyMore: Bool = false

    private var currentWord: BayaanStudyWordItem? {
        guard selectedWordIndex >= 0, selectedWordIndex < allWords.count else { return nil }
        return allWords[selectedWordIndex]
    }

    private var activeVerseKey: String {
        currentWord?.verseKey ?? verseKeys.first ?? "1:1"
    }

    private var wordsInActiveVerse: [BayaanStudyWordItem] {
        allWords.filter { $0.verseKey == activeVerseKey }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Exact RN segmented tab bar (`styles.tabs` in WordStudyContent.tsx)
            HStack(spacing: 0) {
                ForEach(StudyTab.allCases, id: \.self) { tab in
                    let isSelected = activeTab == tab
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        activeTab = tab
                        if tab == .books && !booksLoaded {
                            loadBooks()
                        }
                    } label: {
                        Text(tab.rawValue)
                            .font(theme.manropeSemiBold(13))
                            .foregroundStyle(isSelected ? theme.textColor : theme.secondary80)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 38)
                            .background(
                                RoundedRectangle(cornerRadius: bayaanMS(8), style: .continuous)
                                    .fill(isSelected ? theme.backgroundColor : Color.clear)
                                    .shadow(color: isSelected ? Color.black.opacity(0.08) : .clear, radius: 4, x: 0, y: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: bayaanMS(10), style: .continuous)
                    .fill(theme.subtle)
            )
            .padding(.bottom, 10)

            if isLoading {
                Spacer()
                ProgressView()
                    .tint(theme.textSecondary)
                Spacer()
            } else if activeTab == .words {
                wordsTabContent
            } else {
                booksTabContent
            }
        }
        .onAppear {
            loadInitialWords()
        }
        .onDisappear {
            audioPlayer.stop()
        }
    }

    // MARK: - Words Tab

    @ViewBuilder
    private var wordsTabContent: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // Multi-verse part selector (when a range is studied)
                    if verseKeys.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: bayaanMS(6)) {
                                ForEach(verseKeys.reversed(), id: \.self) { vk in
                                    let selected = vk == activeVerseKey
                                    Button {
                                        if let idx = allWords.firstIndex(where: { $0.verseKey == vk }) {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                            selectedWordIndex = idx
                                            ensureWordContextLoaded(allWords[idx])
                                        }
                                    } label: {
                                        Text(vk)
                                            .font(theme.manropeSemiBold(12))
                                            .foregroundStyle(selected ? theme.backgroundColor : theme.textColor)
                                            .padding(.horizontal, bayaanMS(10))
                                            .padding(.vertical, bayaanMS(5))
                                            .background(
                                                Capsule().fill(selected ? theme.textColor : theme.subtle)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.bottom, bayaanMS(8))
                    }

                    // Exact RN WBW Word Grid container (`styles.wbwWrapper`)
                    BayaanRTLFlowLayout(horizontalSpacing: bayaanMS(6), verticalSpacing: bayaanMS(8)) {
                        ForEach(wordsInActiveVerse) { w in
                            let isSelected = !showAllWords && currentWord?.id == w.id
                            Button {
                                if let idx = allWords.firstIndex(where: { $0.id == w.id }) {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    selectedWordIndex = idx
                                    showAllWords = false
                                    ensureWordContextLoaded(w)
                                }
                            } label: {
                                VStack(spacing: 2) {
                                    Text(w.displayText)
                                        .font(theme.quranWord(max(20, min(28, theme.arabicFontSize))))
                                        .foregroundStyle(theme.textColor)
                                    if theme.wbwShowTranslation, let tr = w.wbw?.translation, !tr.isEmpty {
                                        Text(tr)
                                            .font(theme.manropeMedium(10))
                                            .foregroundStyle(theme.textSecondary.opacity(0.75))
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.horizontal, bayaanMS(8))
                                .padding(.vertical, bayaanMS(5))
                                .background(
                                    RoundedRectangle(cornerRadius: bayaanMS(10), style: .continuous)
                                        .fill(isSelected ? theme.textColor.opacity(0.09) : Color.clear)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: bayaanMS(10), style: .continuous)
                                        .strokeBorder(
                                            isSelected ? theme.textColor.opacity(0.18) : Color.clear,
                                            lineWidth: 1
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, bayaanMS(10))
                    .padding(.vertical, bayaanMS(8))
                    .background(
                        RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                            .fill(theme.subtle)
                            .overlay(
                                RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                                    .strokeBorder(theme.subtleBorder, lineWidth: 1)
                            )
                    )
                    .padding(.bottom, 10)

                    // Exact RN hintRow (`styles.hintRow` + monochrome `styles.toggle`)
                    HStack(spacing: bayaanMS(8)) {
                        Text(showAllWords ? "" : "Tap a word to study it")
                            .font(theme.manropeRegular(11.5))
                            .foregroundStyle(theme.secondary80)
                        Spacer()
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            showAllWords.toggle()
                        } label: {
                            Text(showAllWords ? "One word" : "Whole verse")
                                .font(theme.manropeSemiBold(11.5))
                                .foregroundStyle(theme.textColor)
                                .padding(.horizontal, bayaanMS(10))
                                .frame(minHeight: 28)
                                .background(
                                    RoundedRectangle(cornerRadius: bayaanMS(8), style: .continuous)
                                        .fill(theme.subtlePill)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.bottom, 8)

                    if showAllWords {
                        // Exact RN `CompactWordCard` list
                        LazyVStack(spacing: 8) {
                            ForEach(wordsInActiveVerse) { word in
                                compactWordCard(word)
                            }
                        }
                    } else if let word = currentWord {
                        // Exact RN unified `WordCard`
                        wordDetailCard(word)
                            .id("word-card-top")
                    }

                    // Exact RN sources footnote (`irab.sources`)
                    Text("Word i'rab generated from The Quranic Treebank (built on the Quranic Arabic Corpus, University of Leeds) and cross-checked word by word against MASAQ (University of Jordan). Where the two read a word differently, the other reading is shown as «وجه آخر». Morphology (root, pattern, verb form, number and gender) is from the same corpus; occurrence counts are over the whole Quran. Shown for the Hafs text.")
                        .font(theme.manropeRegular(11))
                        .foregroundStyle(theme.secondary80)
                        .lineSpacing(3)
                        .padding(.top, 16)
                        .padding(.horizontal, 4)
                        .padding(.bottom, 20)
                }
                .padding(.top, 4)
            }

            // Exact RN sticky RTL `stepBar` (`WordStudyContent.tsx`)
            if !showAllWords && !allWords.isEmpty {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(theme.subtleBorder)
                        .frame(height: 1)
                    HStack(spacing: bayaanMS(8)) {
                        // Physical LEFT = Next (Quran RTL reading order)
                        Button {
                            stepWord(by: 1)
                            proxy.scrollTo("word-card-top", anchor: .top)
                        } label: {
                            HStack(spacing: bayaanMS(4)) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: bayaanMS(15), weight: .medium))
                                Text("Next")
                                    .font(theme.manropeSemiBold(14))
                            }
                            .foregroundStyle(selectedWordIndex < allWords.count - 1 ? theme.textColor : theme.textColor.opacity(0.3))
                            .padding(.horizontal, bayaanMS(14))
                            .frame(minWidth: 44, minHeight: 44)
                            .background(
                                RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                    .fill(theme.subtle)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                            .strokeBorder(theme.subtleBorder, lineWidth: 1)
                                    )
                            )
                            .opacity(selectedWordIndex < allWords.count - 1 ? 1.0 : 0.4)
                        }
                        .disabled(selectedWordIndex >= allWords.count - 1)
                        .buttonStyle(.plain)

                        Spacer()

                        Text("Word \(selectedWordIndex + 1) of \(allWords.count)")
                            .font(theme.manropeSemiBold(12.5))
                            .foregroundStyle(theme.textTertiary)
                            .tracking(0.3)

                        Spacer()

                        // Physical RIGHT = Previous
                        Button {
                            stepWord(by: -1)
                            proxy.scrollTo("word-card-top", anchor: .top)
                        } label: {
                            HStack(spacing: bayaanMS(4)) {
                                Text("Previous")
                                    .font(theme.manropeSemiBold(14))
                                Image(systemName: "chevron.right")
                                    .font(.system(size: bayaanMS(15), weight: .medium))
                            }
                            .foregroundStyle(selectedWordIndex > 0 ? theme.textColor : theme.textColor.opacity(0.3))
                            .padding(.horizontal, bayaanMS(14))
                            .frame(minWidth: 44, minHeight: 44)
                            .background(
                                RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                    .fill(theme.subtle)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                            .strokeBorder(theme.subtleBorder, lineWidth: 1)
                                    )
                            )
                            .opacity(selectedWordIndex > 0 ? 1.0 : 0.4)
                        }
                        .disabled(selectedWordIndex <= 0)
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 12)
                    .padding(.bottom, 18)
                }
            }
        }
    }

    // MARK: - Unified Single Word Card (Exact 1:1 `WordCard.tsx`)

    @ViewBuilder
    private func wordDetailCard(_ word: BayaanStudyWordItem) -> some View {
        let wordKey = "\(word.verseKey):\(word.position)"
        let isPlaying = audioPlayer.playingKey == wordKey
        let isAudioLoading = audioPlayer.loadingKey == wordKey
        let readings = readingsCache[wordKey] ?? nil
        let verseGharib = (gharibByVerse[word.verseKey] ?? []).filter { g in
            guard let f = g.wordFrom, let t = g.wordTo else { return false }
            return word.position >= f && word.position <= t
        }
        let verseRasm = (rasmByVerse[word.verseKey] ?? []).filter { r in
            word.position >= r.wordFrom && word.position <= r.wordTo
        }
        let otherRewayah = theme.rewayah != "hafs"

        // ONE unified bordered card (`styles.card` in WordCard.tsx)
        VStack(alignment: .leading, spacing: 0) {
            // 1. Centered Header (`styles.header`)
            VStack(spacing: bayaanMS(4)) {
                if otherRewayah {
                    Text("Hafs")
                        .font(theme.manropeSemiBold(11))
                        .foregroundStyle(theme.textColor.opacity(0.85))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(theme.subtlePill))
                }

                // Header Word (`arabicFontSize * 1.45`)
                Text(word.displayText)
                    .font(theme.quranWord(round(max(24, min(32, theme.arabicFontSize)) * 1.45)))
                    .foregroundStyle(theme.textColor)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 2)

                // Gloss line: transliteration · “translation”
                if let wbw = word.wbw, (!wbw.transliteration.isEmpty || !wbw.translation.isEmpty) {
                    glossText(transliteration: wbw.transliteration, translation: wbw.translation)
                        .multilineTextAlignment(.center)
                }

                // Header Row: Play Pill + Reference ("1:4 · word 1")
                HStack(spacing: bayaanMS(10)) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        audioPlayer.togglePlay(verseKey: word.verseKey, position: word.position)
                    } label: {
                        HStack(spacing: bayaanMS(6)) {
                            if isAudioLoading {
                                ProgressView()
                                    .scaleEffect(0.7)
                                    .tint(theme.textColor)
                            } else {
                                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: bayaanMS(11), weight: .semibold))
                                    .foregroundStyle(theme.textColor)
                            }
                            Text(isAudioLoading ? "Loading" : (isPlaying ? "Pause" : "Play"))
                                .font(theme.manropeSemiBold(12))
                                .foregroundStyle(theme.textColor)
                        }
                        .padding(.horizontal, bayaanMS(10))
                        .frame(minHeight: 30)
                        .background(Capsule().fill(theme.subtlePill))
                    }
                    .buttonStyle(.plain)

                    Text("\(word.verseKey) · word \(word.position)")
                        .font(theme.manropeMedium(12))
                        .foregroundStyle(theme.secondary80)
                }
                .padding(.top, 2)

                if otherRewayah {
                    Text("Meanings, audio, i'rab, morphology and rasm are for Hafs.")
                        .font(theme.manropeRegular(11.5))
                        .foregroundStyle(theme.secondary80)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, bayaanMS(14))
            .padding(.top, bayaanMS(12))
            .padding(.bottom, bayaanMS(10))

            // 2. Readings Section (`WordReadingsSection.tsx`)
            if let readings {
                readingsSection(readings)
                    .padding(.horizontal, bayaanMS(14))
                    .padding(.bottom, bayaanMS(12))
            }

            // 3. I'rab Collapsible Section (`SectionShell`)
            if let irab = word.irab, (!irab.entries.isEmpty || irab.agreed) {
                sectionShell(title: "I'rab", isOpen: $expandIrab) {
                    VStack(alignment: .trailing, spacing: 6) {
                        ForEach(irab.entries) { entry in
                            irabEntryRow(entry, verseKey: word.verseKey)
                        }
                        if irab.agreed {
                            HStack(spacing: bayaanMS(5)) {
                                Image(systemName: "checkmark.circle")
                                    .font(.system(size: bayaanMS(12)))
                                    .foregroundStyle(theme.readableAccent)
                                Text("Confirmed by two independent analyses")
                                    .font(theme.manropeMedium(11))
                                    .foregroundStyle(theme.secondary80)
                                Spacer()
                            }
                            .padding(.top, 4)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }

            // 4. Morphology (ṣarf) Collapsible Section (`SectionShell`)
            if let irab = word.irab, !irab.morph.isEmpty {
                let rootFact = irab.morph.first(where: { $0.label == "الجذر" })
                let lemmaFact = irab.morph.first(where: { $0.label == "الأصل المعجمي" })
                let restFacts = irab.morph.filter { $0.label != "الجذر" && $0.label != "الأصل المعجمي" }
                let headed = rootFact != nil || lemmaFact != nil
                let shownRest = (!headed || expandMorphologyMore) ? restFacts : []

                sectionShell(title: "Morphology (ṣarf)", isOpen: $expandMorphology) {
                    VStack(alignment: .leading, spacing: 6) {
                        VStack(spacing: 0) {
                            if let root = rootFact {
                                morphRow(label: "الجذر", showTopBorder: false) {
                                    HStack {
                                        Spacer()
                                        Button {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                            onOpenRootSearch(root.value, lemmaFact?.value)
                                        } label: {
                                            HStack(spacing: bayaanMS(6)) {
                                                Text(root.value)
                                                    .font(theme.scheherazade(15.5, bold: true))
                                                    .foregroundStyle(theme.textColor)
                                                Image(systemName: "magnifyingglass")
                                                    .font(.system(size: bayaanMS(13)))
                                                    .foregroundStyle(theme.textColor.opacity(0.7))
                                            }
                                            .padding(.horizontal, bayaanMS(10))
                                            .frame(minHeight: 32)
                                            .background(
                                                RoundedRectangle(cornerRadius: bayaanMS(10), style: .continuous)
                                                    .fill(theme.subtle)
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: bayaanMS(10), style: .continuous)
                                                            .strokeBorder(theme.textColor.opacity(0.12), lineWidth: 1)
                                                    )
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            if let lemma = lemmaFact {
                                morphRow(label: "الأصل المعجمي", showTopBorder: rootFact != nil) {
                                    Text(lemma.value)
                                        .font(theme.scheherazade(15.5))
                                        .foregroundStyle(theme.textColor)
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                }
                            }

                            ForEach(Array(shownRest.enumerated()), id: \.element.id) { idx, fact in
                                morphRow(label: fact.label, showTopBorder: (rootFact != nil || lemmaFact != nil || idx > 0)) {
                                    Text(fact.value)
                                        .font(theme.scheherazade(15.5))
                                        .foregroundStyle(theme.textColor)
                                        .multilineTextAlignment(.trailing)
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                }
                            }
                        }
                        .padding(.horizontal, bayaanMS(10))
                        .padding(.vertical, bayaanMS(6))
                        .background(
                            RoundedRectangle(cornerRadius: bayaanMS(10), style: .continuous)
                                .fill(theme.subtle)
                        )

                        if headed && !restFacts.isEmpty {
                            Button {
                                expandMorphologyMore.toggle()
                            } label: {
                                Text(expandMorphologyMore ? "Show less" : "Show more")
                                    .font(theme.manropeSemiBold(13))
                                    .foregroundStyle(theme.textColor)
                                    .padding(.horizontal, bayaanMS(8))
                                    .frame(minHeight: 28)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // 5. Arabic meaning (Gharib — exact `GharibSection.tsx` + `word-study/styles.ts`)
            if !verseGharib.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Arabic meaning")
                        .font(theme.manropeSemiBold(14))
                        .foregroundStyle(theme.textColor)
                        .padding(.bottom, 2)

                    ForEach(Array(verseGharib.enumerated()), id: \.element.id) { idx, entry in
                        let isLong = entry.gloss.count > 400
                        let isOpen = expandedGharib.contains(entry.id)
                        VStack(alignment: .trailing, spacing: 2) {
                            if idx > 0 {
                                Rectangle().fill(theme.hairline).frame(height: 0.5).padding(.bottom, 4)
                            }
                            Text(isLong && !isOpen ? String(entry.gloss.prefix(400)) + "…" : entry.gloss)
                                .font(theme.scheherazade(16))
                                .foregroundStyle(theme.textColor)
                                .multilineTextAlignment(.trailing)
                                .lineSpacing(6)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .environment(\.layoutDirection, .rightToLeft)
                            Text("\(entry.sourceNameAr) — \(entry.authorAr)")
                                .font(theme.scheherazade(14))
                                .foregroundStyle(theme.secondary85)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .environment(\.layoutDirection, .rightToLeft)
                            if isLong {
                                HStack {
                                    Button {
                                        if isOpen { expandedGharib.remove(entry.id) }
                                        else { expandedGharib.insert(entry.id) }
                                    } label: {
                                        Text(isOpen ? "Show less" : "Show more")
                                            .font(theme.manropeSemiBold(13))
                                            .foregroundStyle(theme.textColor)
                                            .padding(.horizontal, bayaanMS(8))
                                            .frame(minHeight: 28)
                                    }
                                    .buttonStyle(.plain)
                                    Spacer()
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .padding(.horizontal, bayaanMS(12))
                .padding(.vertical, bayaanMS(8))
                .background(
                    RoundedRectangle(cornerRadius: bayaanMS(10), style: .continuous)
                        .fill(theme.subtle)
                )
                .padding(.horizontal, bayaanMS(14))
                .padding(.top, bayaanMS(12))
                .padding(.bottom, verseRasm.isEmpty ? bayaanMS(14) : 0)
            }

            // 6. Rasm Section (exact `RasmSection.tsx` + `word-study/styles.ts`)
            if let r = verseRasm.first, !r.notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Rasm")
                        .font(theme.manropeSemiBold(14))
                        .foregroundStyle(theme.textColor)
                        .padding(.bottom, 2)

                    HStack(spacing: bayaanMS(12)) {
                        Text("Mushaf")
                            .font(theme.manropeMedium(13))
                            .foregroundStyle(theme.secondary85)
                            .frame(minWidth: bayaanMS(72), alignment: .leading)
                        Text(word.displayText)
                            .font(theme.scheherazade(16))
                            .foregroundStyle(theme.textColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    HStack(spacing: bayaanMS(12)) {
                        Text("Standard")
                            .font(theme.manropeMedium(13))
                            .foregroundStyle(theme.secondary85)
                            .frame(minWidth: bayaanMS(72), alignment: .leading)
                        Text(highlightedImlaei(r))
                            .font(theme.scheherazade(16))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    ForEach(r.notes) { note in
                        (Text(rasmKindLabel(note.kind)).font(theme.manropeSemiBold(14))
                         + Text(": " + rasmNoteText(note)).font(theme.manropeRegular(14)))
                            .foregroundStyle(theme.textColor)
                            .padding(.top, 4)
                    }

                    Text("Standard spelling from \(r.sourceNameEn.isEmpty ? "Tanzil" : r.sourceNameEn). Shown for the Hafs text.")
                        .font(theme.manropeRegular(13))
                        .foregroundStyle(theme.secondary85)
                        .padding(.top, 6)
                }
                .padding(.horizontal, bayaanMS(12))
                .padding(.vertical, bayaanMS(8))
                .background(
                    RoundedRectangle(cornerRadius: bayaanMS(10), style: .continuous)
                        .fill(theme.subtle)
                )
                .padding(.horizontal, bayaanMS(14))
                .padding(.top, bayaanMS(12))
                .padding(.bottom, bayaanMS(14))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                .strokeBorder(theme.hairline, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous))
    }

    // MARK: - WordCard Internal Subcomponents

    private func glossText(transliteration: String, translation: String) -> Text {
        var result = Text("")
        if !transliteration.isEmpty {
            result = result + Text(transliteration).font(theme.manropeMedium(14)).italic().foregroundColor(theme.secondary80)
        }
        if !transliteration.isEmpty && !translation.isEmpty {
            result = result + Text(" · ").font(theme.manropeMedium(14)).foregroundColor(theme.secondary80)
        }
        if !translation.isEmpty {
            result = result + Text("“\(translation)”").font(theme.manropeMedium(14)).foregroundColor(theme.secondary80)
        }
        return result
    }

    @ViewBuilder
    private func sectionShell<Content: View>(
        title: String,
        isOpen: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(theme.hairline)
                .frame(height: 0.5)
            Button {
                isOpen.wrappedValue.toggle()
            } label: {
                HStack {
                    Text(title)
                        .font(theme.manropeSemiBold(14))
                        .foregroundStyle(theme.textColor)
                    Spacer()
                    Image(systemName: isOpen.wrappedValue ? "chevron.up" : "chevron.down")
                        .font(.system(size: bayaanMS(14), weight: .medium))
                        .foregroundStyle(theme.textColor.opacity(0.7))
                }
                .padding(.horizontal, bayaanMS(14))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen.wrappedValue {
                content()
                    .padding(.horizontal, bayaanMS(14))
                    .padding(.bottom, bayaanMS(12))
            }
        }
    }

    @ViewBuilder
    private func morphRow<Value: View>(
        label: String,
        showTopBorder: Bool,
        @ViewBuilder value: () -> Value
    ) -> some View {
        VStack(spacing: 0) {
            if showTopBorder {
                Rectangle().fill(theme.hairline).frame(height: 0.5)
            }
            HStack(alignment: .top, spacing: bayaanMS(10)) {
                value()
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Text(label)
                    .font(theme.scheherazade(14, bold: true))
                    .foregroundStyle(theme.readableAccent)
                    .frame(width: bayaanMS(96), alignment: .trailing)
            }
            .padding(.vertical, 3)
        }
    }

    @ViewBuilder
    private func readingsSection(_ readings: BayaanWordReadings) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("READINGS")
                .font(theme.manropeSemiBold(12))
                .tracking(0.5)
                .foregroundStyle(theme.secondary80)
                .padding(.top, 8)
                .padding(.bottom, 8)

            Text(readings.groups.count > 1 ? "Read differently across the rewayat" : "Read the same way in all 8 rewayat")
                .font(theme.manropeMedium(14))
                .foregroundStyle(theme.textColor.opacity(0.85))

            if !readings.groups.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(readings.groups.enumerated()), id: \.element.id) { idx, group in
                        let isCurrent = group.members.contains(where: { $0.rewayahId == theme.rewayah })
                        let narrators = group.members.map { BayaanRewayahLabels.shortLabel($0.rewayahId) }.joined(separator: ", ")
                        VStack(spacing: 0) {
                            if idx > 0 {
                                Rectangle().fill(theme.subtleBorder).frame(height: 0.5)
                            }
                            HStack(alignment: .top, spacing: 12) {
                                if group.kind == "differs" {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(BayaanNativeSheetTheme.rewayahDiffBar)
                                        .frame(width: 3)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    if group.kind == "notRead" {
                                        Text("Not read")
                                            .font(theme.manropeSemiBold(15))
                                            .foregroundStyle(theme.textColor.opacity(0.85))
                                    } else {
                                        Text(group.text)
                                            .font(theme.quranWord(bayaanMS(24)))
                                            .foregroundStyle(theme.textColor)
                                            .frame(maxWidth: .infinity, alignment: .trailing)
                                            .environment(\.layoutDirection, .rightToLeft)
                                    }
                                    HStack(spacing: 8) {
                                        Text(narrators)
                                            .font(theme.manropeMedium(14))
                                            .foregroundStyle(theme.textColor.opacity(0.85))
                                        if isCurrent {
                                            Text("Current")
                                                .font(theme.manropeSemiBold(11))
                                                .foregroundStyle(theme.textColor.opacity(0.85))
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 2)
                                                .background(Capsule().fill(theme.subtlePill))
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                        .fill(theme.subtle)
                        .overlay(
                            RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                                .strokeBorder(theme.subtleBorder, lineWidth: 1)
                        )
                )
                .padding(.top, 12)
            }

            Text("Covers 8 rewayat from 4 of the 10 readers. Most differences in pronunciation rules, such as madd length and tashil, are not listed.")
                .font(theme.manropeRegular(12))
                .foregroundStyle(theme.secondary80)
                .padding(.top, 8)
            Text("Text of each rewayah from the KFGQPC riwayah editions.")
                .font(theme.manropeRegular(12))
                .foregroundStyle(theme.secondary80)
                .padding(.top, 4)
        }
    }

    @ViewBuilder
    private func irabEntryRow(_ entry: BayaanIrabEntry, verseKey: String) -> some View {
        let tokens = BayaanStudyDatabaseHost.splitIrabRefs(entry.text, verseKey: verseKey)
        let labelStr: String? = entry.kind == .implied ? "Implied" : (entry.label.isEmpty ? nil : entry.label)

        let combinedText: Text = {
            var t = Text("")
            if let l = labelStr {
                t = t + Text("\(l): ").font(theme.scheherazade(17, bold: true)).foregroundColor(theme.readableAccent)
            }
            for tok in tokens {
                switch tok {
                case .text(_, let s):
                    let fg: Color = entry.kind == .phrase
                        ? theme.textColor.opacity(0.82)
                        : (entry.kind == .implied ? theme.textColor.opacity(0.75) : theme.textColor)
                    t = t + Text(s).font(theme.scheherazade(17)).foregroundColor(fg)
                case .ref(_, let vk, let pos):
                    let w = wordTextForRef(verseKey: vk, position: pos) ?? "word \(pos)"
                    t = t + Text("«\(w)»").font(theme.scheherazade(17, bold: true)).foregroundColor(theme.readableAccent)
                }
            }
            return t
        }()

        HStack(spacing: 0) {
            combinedText
                .multilineTextAlignment(.trailing)
                .lineSpacing(6)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .environment(\.layoutDirection, .rightToLeft)
            if entry.kind == .phrase {
                Rectangle()
                    .fill(theme.accentColor.opacity(0.45))
                    .frame(width: 2)
                    .padding(.leading, bayaanMS(8))
            }
        }
        .padding(.horizontal, entry.kind == .alt ? bayaanMS(8) : 0)
        .padding(.vertical, 3)
        .background(
            entry.kind == .alt
                ? RoundedRectangle(cornerRadius: bayaanMS(8), style: .continuous).fill(theme.accentColor.opacity(0.07))
                : nil
        )
    }

    @ViewBuilder
    private func compactWordCard(_ word: BayaanStudyWordItem) -> some View {
        Button {
            if let idx = allWords.firstIndex(where: { $0.id == word.id }) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                selectedWordIndex = idx
                showAllWords = false
                ensureWordContextLoaded(word)
            }
        } label: {
            VStack(alignment: .trailing, spacing: 6) {
                HStack(alignment: .center, spacing: bayaanMS(10)) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let tr = word.wbw?.translation, !tr.isEmpty {
                            Text(tr)
                                .font(theme.manropeMedium(13))
                                .foregroundStyle(theme.textColor)
                        }
                        Text("word \(word.position)")
                            .font(theme.manropeMedium(12))
                            .foregroundStyle(theme.secondary80)
                    }
                    Spacer()
                    Text(word.displayText)
                        .font(theme.quranWord(round(max(20, min(28, theme.arabicFontSize)) * 1.15)))
                        .foregroundStyle(theme.textColor)
                }

                if let irab = word.irab {
                    ForEach(irab.entries) { entry in
                        irabEntryRow(entry, verseKey: word.verseKey)
                    }
                }
            }
            .padding(.horizontal, bayaanMS(14))
            .padding(.vertical, bayaanMS(10))
            .overlay(
                RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                    .strokeBorder(theme.hairline, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Classical I'rab Books Tab (Exact `IrabBooksTab` in IrabContent.tsx)

    @ViewBuilder
    private var booksTabContent: some View {
        let grouped = Dictionary(grouping: bookPassages, by: \.bookId)
        let sortedBookIds = grouped.keys.sorted()

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Each passage is the page of the book that discusses this verse, so it can also cover the verses around it.")
                    .font(theme.manropeRegular(11.5))
                    .foregroundStyle(theme.secondary80)
                    .padding(.bottom, 4)

                if sortedBookIds.isEmpty {
                    Text("These books have no passage for this verse.")
                        .font(theme.manropeRegular(13))
                        .foregroundStyle(theme.secondary80)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 24)
                } else {
                    ForEach(sortedBookIds, id: \.self) { bookId in
                        if let passages = grouped[bookId], let first = passages.first {
                            VStack(alignment: .trailing, spacing: 0) {
                                Text(first.bookNameAr)
                                    .font(theme.scheherazade(19, bold: true))
                                    .foregroundStyle(theme.textColor)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                    .environment(\.layoutDirection, .rightToLeft)
                                Text(first.authorAr)
                                    .font(theme.scheherazade(14))
                                    .foregroundStyle(theme.secondary80)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                    .environment(\.layoutDirection, .rightToLeft)
                                    .padding(.bottom, 4)

                                ForEach(passages) { p in
                                    let isLong = p.text.count > 700
                                    let isOpen = expandedPassages.contains(p.id)
                                    VStack(alignment: .trailing, spacing: 4) {
                                        Rectangle().fill(theme.hairline).frame(height: 1)
                                            .padding(.bottom, 6)
                                        if !p.part.isEmpty || !p.page.isEmpty {
                                            HStack {
                                                Text("Vol. \(p.part), p. \(p.page)")
                                                    .font(theme.manropeMedium(10.5))
                                                    .foregroundStyle(theme.secondary80)
                                                Spacer()
                                            }
                                        }
                                        Text(isLong && !isOpen ? String(p.text.prefix(700)) + "…" : p.text)
                                            .font(theme.scheherazade(17))
                                            .foregroundStyle(theme.textColor)
                                            .multilineTextAlignment(.trailing)
                                            .lineSpacing(8)
                                            .frame(maxWidth: .infinity, alignment: .trailing)
                                            .environment(\.layoutDirection, .rightToLeft)
                                        if isLong {
                                            HStack {
                                                Button {
                                                    if isOpen { expandedPassages.remove(p.id) }
                                                    else { expandedPassages.insert(p.id) }
                                                } label: {
                                                    Text(isOpen ? "Show less" : "Read more")
                                                        .font(theme.manropeSemiBold(13))
                                                        .foregroundStyle(theme.textColor)
                                                        .padding(.horizontal, bayaanMS(8))
                                                        .frame(minHeight: 28)
                                                }
                                                .buttonStyle(.plain)
                                                Spacer()
                                            }
                                        }
                                    }
                                    .padding(.top, 6)
                                }
                            }
                            .padding(.horizontal, bayaanMS(14))
                            .padding(.vertical, bayaanMS(10))
                            .overlay(
                                RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                                    .strokeBorder(theme.hairline, lineWidth: 1)
                            )
                            .padding(.top, 10)
                        }
                    }
                }

                Text("Text from Quranpedia (quranpedia.net).")
                    .font(theme.manropeRegular(11))
                    .foregroundStyle(theme.secondary80)
                    .padding(.top, 16)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 24)
            }
            .padding(.top, 4)
        }
    }

    // MARK: - Helpers & Async Data Loading

    private func wordTextForRef(verseKey: String, position: Int) -> String? {
        if let local = allWords.first(where: { $0.verseKey == verseKey && $0.position == position }) {
            return local.text
        }
        return BayaanStudyDatabaseHost.shared.getQuotableHafsWord(verseKey: verseKey, wbwPosition: position)
    }

    private func stepWord(by delta: Int) {
        let next = selectedWordIndex + delta
        guard next >= 0, next < allWords.count else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        selectedWordIndex = next
        ensureWordContextLoaded(allWords[next])
    }

    private func loadInitialWords() {
        guard allWords.isEmpty else { return }
        let keys = verseKeys
        let initialKey = initialWordKey
        DispatchQueue.global(qos: .userInitiated).async {
            let built = BayaanStudyDatabaseHost.shared.buildStudyWords(verseKeys: keys)
            let startIdx: Int
            if let target = initialKey, let idx = built.firstIndex(where: { $0.id == target }) {
                startIdx = idx
            } else {
                startIdx = 0
            }
            DispatchQueue.main.async {
                self.allWords = built
                self.selectedWordIndex = startIdx
                self.isLoading = false
                if startIdx < built.count {
                    self.ensureWordContextLoaded(built[startIdx])
                }
            }
        }
    }

    private func ensureWordContextLoaded(_ word: BayaanStudyWordItem) {
        let vk = word.verseKey
        let pos = word.position
        let key = "\(vk):\(pos)"

        let needGharib = gharibByVerse[vk] == nil
        let needRasm = rasmByVerse[vk] == nil
        let needReadings = readingsCache[key] == nil
        guard needGharib || needRasm || needReadings else { return }

        DispatchQueue.global(qos: .userInitiated).async {
            let host = BayaanStudyDatabaseHost.shared
            let g = needGharib ? host.getGharib(verseKey: vk) : nil
            let r = needRasm ? host.getRasm(verseKey: vk) : nil
            let rd: BayaanWordReadings? = needReadings ? host.getWordReadings(verseKey: vk, wbwPosition: pos) : nil

            DispatchQueue.main.async {
                if let g { self.gharibByVerse[vk] = g }
                if let r { self.rasmByVerse[vk] = r }
                if needReadings { self.readingsCache[key] = rd }
            }
        }
    }

    private func loadBooks() {
        let keys = verseKeys
        DispatchQueue.global(qos: .userInitiated).async {
            let passages = BayaanStudyDatabaseHost.shared.getIrabBooks(verseKeys: keys)
            DispatchQueue.main.async {
                self.bookPassages = passages
                self.booksLoaded = true
            }
        }
    }

    private func highlightedImlaei(_ r: BayaanWordRasm) -> AttributedString {
        var attr = AttributedString(r.imlaei)
        attr.foregroundColor = theme.textColor
        let utf16Count = r.imlaei.utf16.count
        for note in r.notes {
            if let f = note.markFrom, let t = note.markTo,
               f >= 0, t <= utf16Count, t > f,
               let r1 = Range<String.Index>(NSRange(location: f, length: t - f), in: r.imlaei),
               let aStart = AttributedString.Index(r1.lowerBound, within: attr),
               let aEnd = AttributedString.Index(r1.upperBound, within: attr) {
                attr[aStart..<aEnd].foregroundColor = theme.readableAccent
            }
        }
        return attr
    }

    private func rasmKindLabel(_ kind: String) -> String {
        switch kind {
        case "hadhf": return "Omitted (ḥadhf)"
        case "ziyada": return "Added (ziyādah)"
        case "badal": return "Substituted (badal)"
        case "hamz": return "Hamza (hamz)"
        case "wasl": return "Joined (waṣl)"
        case "fasl": return "Separated (faṣl)"
        default: return kind.capitalized
        }
    }

    private func rasmNoteText(_ note: BayaanRasmNote) -> String {
        switch note.kind {
        case "hadhf": return "«\(note.standard)» is not written in the mushaf."
        case "ziyada": return "The mushaf writes an extra «\(note.mushaf)»."
        case "badal": return "«\(note.standard)» is written as «\(note.mushaf)» in the mushaf."
        case "hamz": return "The hamza is written «\(note.mushaf)» in the mushaf and «\(note.standard)» in the standard spelling."
        case "wasl": return "Written as one word in the mushaf; the standard spelling separates it."
        case "fasl": return "Written apart in the mushaf; the standard spelling joins the words."
        default: return "\(note.standard) → \(note.mushaf)"
        }
    }
}

// MARK: - 1:1 Native SwiftUI Root Search Screen (Literal Translation of RootResults.tsx, RootLemmaChips.tsx & VerseHitRow.tsx)

@available(iOS 16.0, *)
struct BayaanRootSearchView: View {
    let rootText: String
    let initialLemma: String?
    let theme: BayaanNativeSheetTheme
    let onSelectVerse: (String, Int, [Int]) -> Void

    struct LemmaBucket: Identifiable {
        let id: Int
        let lemma: String?
        let words: Int
        let ayahs: Int
        let postings: [(verseIndex: Int, position: Int)]
    }

    struct VerseOccurrence: Identifiable {
        var id: String { verseKey }
        let verseKey: String
        let surahName: String
        let pageNumber: Int
        let matchedPositions: [Int]
        let arabicWords: [BayaanDKWord]
    }

    @State private var lemmas: [LemmaBucket] = []
    @State private var selectedLemmaId: Int? = nil
    @State private var totalWords: Int = 0
    @State private var totalAyahs: Int = 0
    @State private var visibleLimit: Int = 40
    @State private var isLoading: Bool = true

    private var filteredOccurrences: [VerseOccurrence] {
        let activeBuckets = selectedLemmaId == nil
            ? lemmas
            : lemmas.filter { $0.id == selectedLemmaId }

        var byVerse: [Int: [Int]] = [:]
        var verseOrder: [Int] = []
        for bucket in activeBuckets {
            for (vIdx, pos) in bucket.postings {
                if byVerse[vIdx] == nil {
                    verseOrder.append(vIdx)
                    byVerse[vIdx] = [pos]
                } else if !(byVerse[vIdx]?.contains(pos) ?? false) {
                    byVerse[vIdx]?.append(pos)
                }
            }
        }
        verseOrder.sort()

        let host = BayaanStudyDatabaseHost.shared
        return verseOrder.prefix(visibleLimit).compactMap { vIdx in
            guard let vk = host.verseKey(forVerseIndex: vIdx) else { return nil }
            let surahNum = Int(vk.split(separator: ":").first ?? "1") ?? 1
            return VerseOccurrence(
                verseKey: vk,
                surahName: host.surahNameEnglish(surahNum),
                pageNumber: host.pageForVerse(vk),
                matchedPositions: (byVerse[vIdx] ?? []).sorted(),
                arabicWords: host.getDKWords(verseKey: vk, rewayah: "hafs")
            )
        }
    }

    private var totalMatchingAyahCount: Int {
        let activeBuckets = selectedLemmaId == nil
            ? lemmas
            : lemmas.filter { $0.id == selectedLemmaId }
        var seen = Set<Int>()
        for b in activeBuckets {
            for p in b.postings { seen.insert(p.verseIndex) }
        }
        return seen.count
    }

    var body: some View {
        VStack(spacing: 0) {
            if isLoading {
                Spacer()
                ProgressView().tint(theme.textSecondary)
                Spacer()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        // Exact RN `rootHeader` (`QuranResultRowView.tsx`)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Root \(rootText)")
                                .font(theme.manropeSemiBold(20))
                                .foregroundStyle(theme.textColor)
                            Text("\(totalWords) \(totalWords == 1 ? "word" : "words") in \(totalAyahs) \(totalAyahs == 1 ? "ayah" : "ayahs")")
                                .font(theme.manropeMedium(13))
                                .foregroundStyle(theme.secondary80)
                            if theme.rewayah != "hafs" {
                                Text("Searched in the Hafs text")
                                    .font(theme.manropeMedium(13))
                                    .foregroundStyle(theme.textColor)
                            }
                        }
                        .padding(.top, bayaanMS(10))
                        .padding(.bottom, bayaanMS(8))

                        // Exact RN `RootLemmaChips` (monochrome inverted active chip!)
                        if lemmas.count > 1 {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: bayaanMS(8)) {
                                    lemmaChip(label: "All forms", count: totalWords, quranic: false, selected: selectedLemmaId == nil) {
                                        selectedLemmaId = nil
                                        visibleLimit = 40
                                    }
                                    ForEach(lemmas) { l in
                                        lemmaChip(
                                            label: l.lemma ?? "Other forms",
                                            count: l.words,
                                            quranic: l.lemma != nil,
                                            selected: selectedLemmaId == l.id
                                        ) {
                                            selectedLemmaId = l.id
                                            visibleLimit = 40
                                        }
                                    }
                                }
                                .padding(.vertical, bayaanMS(4))
                            }
                            .padding(.bottom, bayaanMS(4))
                        }

                        // Exact RN flat `VerseHitRow`s (NO card boxes!)
                        let rows = filteredOccurrences
                        LazyVStack(spacing: 0) {
                            ForEach(rows) { row in
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    onSelectVerse(row.verseKey, row.pageNumber, row.matchedPositions)
                                } label: {
                                    VStack(alignment: .leading, spacing: bayaanMS(6)) {
                                        HStack(spacing: bayaanMS(8)) {
                                            Text("\(row.surahName) \(row.verseKey)")
                                                .font(theme.manropeSemiBold(14))
                                                .foregroundStyle(theme.textColor)
                                                .lineLimit(1)
                                            Spacer()
                                            if row.matchedPositions.count > 1 {
                                                Text("\(row.matchedPositions.count) matches")
                                                    .font(theme.manropeMedium(11))
                                                    .foregroundStyle(theme.textColor)
                                                    .padding(.horizontal, bayaanMS(8))
                                                    .padding(.vertical, bayaanMS(2))
                                                    .background(
                                                        RoundedRectangle(cornerRadius: bayaanMS(8), style: .continuous)
                                                            .fill(theme.subtleBorder)
                                                    )
                                            }
                                        }
                                        Text(highlightedVerseText(row))
                                            .font(theme.quranWord(bayaanMS(22)))
                                            .multilineTextAlignment(.trailing)
                                            .lineSpacing(6)
                                            .frame(maxWidth: .infinity, alignment: .trailing)
                                            .environment(\.layoutDirection, .rightToLeft)
                                    }
                                    .padding(.vertical, bayaanMS(12))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }

                            if rows.count < totalMatchingAyahCount {
                                let rem = min(totalMatchingAyahCount - rows.count, 40)
                                Button {
                                    visibleLimit += 40
                                } label: {
                                    Text("Show \(rem) more")
                                        .font(theme.manropeSemiBold(14))
                                        .foregroundStyle(theme.textColor)
                                        .frame(maxWidth: .infinity)
                                        .frame(minHeight: 44)
                                        .background(
                                            RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                                .fill(theme.subtle)
                                        )
                                }
                                .buttonStyle(.plain)
                                .padding(.vertical, bayaanMS(8))
                            }
                        }
                        .padding(.bottom, 24)
                    }
                }
            }
        }
        .onAppear {
            loadRootData()
        }
    }

    @ViewBuilder
    private func lemmaChip(
        label: String,
        count: Int,
        quranic: Bool,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: bayaanMS(6)) {
                Text(label)
                    .font(quranic ? theme.uthmani(18) : theme.manropeSemiBold(14))
                    .foregroundStyle(selected ? theme.backgroundColor : theme.textColor)
                Text("\(count)")
                    .font(theme.manropeMedium(14))
                    .foregroundStyle(selected ? theme.backgroundColor : theme.textColor.opacity(0.8))
            }
            .padding(.horizontal, bayaanMS(14))
            .frame(minHeight: bayaanMS(34))
            .background(
                Capsule().fill(selected ? theme.textColor : theme.subtleBorder)
            )
        }
        .buttonStyle(.plain)
    }

    private func highlightedVerseText(_ row: VerseOccurrence) -> AttributedString {
        let matched = Set(row.matchedPositions)
        let hlBg = theme.textColor.opacity(theme.isDarkMode ? 0.22 : 0.25)
        var result = AttributedString()
        for (i, w) in row.arabicWords.enumerated() {
            var seg = AttributedString(i == 0 ? w.text : " " + w.text)
            seg.foregroundColor = theme.textColor
            if matched.contains(w.position) {
                seg.backgroundColor = hlBg
            }
            result.append(seg)
        }
        return result
    }

    private func loadRootData() {
        let targetRoot = rootText.trimmingCharacters(in: .whitespacesAndNewlines)
        BayaanCoreEngineHost.shared.getQuranRootsAsync { roots in
            guard let found = roots.first(where: { ($0["root"] as? String) == targetRoot }),
                  let rootId = found["id"] as? Int
            else {
                DispatchQueue.main.async { self.isLoading = false }
                return
            }
            let tWords = (found["words"] as? Int) ?? 0
            let tAyahs = (found["ayahs"] as? Int) ?? 0

            BayaanCoreEngineHost.shared.searchQuranRootLemmasAsync(rootId: rootId) { rawLemmas in
                let buckets: [LemmaBucket] = rawLemmas.compactMap { row in
                    guard let id = row["id"] as? Int else { return nil }
                    let lemma = row["lemma"] as? String
                    let words = (row["words"] as? Int) ?? 0
                    let ayahs = (row["ayahs"] as? Int) ?? 0
                    let postingsStr = (row["postings"] as? String) ?? ""
                    return LemmaBucket(
                        id: id,
                        lemma: lemma,
                        words: words,
                        ayahs: ayahs,
                        postings: BayaanStudyDatabaseHost.decodePostings(postingsStr)
                    )
                }
                DispatchQueue.main.async {
                    self.totalWords = tWords
                    self.totalAyahs = tAyahs
                    self.lemmas = buckets
                    if let initLemma = initialLemma,
                       let match = buckets.first(where: { $0.lemma == initLemma }) {
                        self.selectedLemmaId = match.id
                    }
                    self.isLoading = false
                }
            }
        }
    }
}
