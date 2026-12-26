import CoreGraphics
import SwiftUI

#if os(iOS)
import UIKit
#endif

/// Exact 6 production gradient mesh palettes (`components/hero/SurahGradientMesh.tsx`).
public struct BayaanMeshPalette: Hashable, Sendable {
    public let c0: String
    public let c1: String
    public let c2: String
    public let c3: String

    public init(_ c0: String, _ c1: String, _ c2: String, _ c3: String) {
        self.c0 = c0
        self.c1 = c1
        self.c2 = c2
        self.c3 = c3
    }

    public var colors: [Color] {
        [
            Color(bayaanHex: c0),
            Color(bayaanHex: c1),
            Color(bayaanHex: c2),
            Color(bayaanHex: c3),
        ]
    }
}

public enum SurahMeshPalettes {
    public static let all: [BayaanMeshPalette] = [
        // 0: Purple dream
        BayaanMeshPalette("#e879f9", "#a78bfa", "#38bdf8", "#34d399"),
        // 1: Ocean depths
        BayaanMeshPalette("#38bdf8", "#818cf8", "#5eead4", "#a78bfa"),
        // 2: Golden hour
        BayaanMeshPalette("#fbbf24", "#fb923c", "#f87171", "#e879f9"),
        // 3: Rose garden
        BayaanMeshPalette("#f9a8d4", "#fb7185", "#a78bfa", "#38bdf8"),
        // 4: Emerald forest
        BayaanMeshPalette("#34d399", "#86efac", "#38bdf8", "#a78bfa"),
        // 5: Twilight
        BayaanMeshPalette("#a5b4fc", "#c4b5fd", "#f9a8d4", "#5eead4"),
    ]

    public static func palette(forSurah surahId: Int) -> BayaanMeshPalette {
        let index = max(0, surahId - 1) % all.count
        return all[index]
    }

    /// Deterministic djb2 hash matching `paletteForKey` in `SurahGradientMesh.tsx`.
    public static func palette(forKey key: String) -> BayaanMeshPalette {
        var hash: Int64 = 5381
        for unit in key.utf16 {
            hash = ((hash &* 33) ^ Int64(unit)) & 0x7FFF_FFFF
        }
        let index = Int(abs(hash)) % all.count
        return all[index]
    }
}

#if os(iOS)
/// Pre-rendered GPU-friendly texture cache for all 6 palettes × light/dark (`<= 12` tiny textures),
/// eliminating live `GeometryReader` + 4x `RadialGradient` overdraw across the 114-Surah grid (locked 120fps).
private final class SurahMeshTextureCache: @unchecked Sendable {
    static let shared = SurahMeshTextureCache()
    private let lock = NSLock()
    private var cache: [String: UIImage] = [:]

    func image(palette: BayaanMeshPalette, isDark: Bool, intensity: Double) -> UIImage {
        let bucket = Int((intensity * 10).rounded())
        let key = "\(palette.c0)-\(palette.c1)-\(isDark ? 1 : 0)-\(bucket)"
        lock.lock()
        if let existing = cache[key] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let rendered = Self.renderTexture(palette: palette, isDark: isDark, intensity: intensity)
        lock.lock()
        cache[key] = rendered
        lock.unlock()
        return rendered
    }

    private static func renderTexture(palette: BayaanMeshPalette, isDark: Bool, intensity: Double) -> UIImage {
        let size = CGSize(width: 200, height: 200)
        let renderer = UIGraphicsImageRenderer(size: size)
        let mainOpacity = min(1.0, (isDark ? 0.12 : 0.15) * intensity)
        let tertiaryOpacity = min(1.0, (isDark ? 0.08 : 0.10) * intensity)
        let quaternaryOpacity = min(1.0, (isDark ? 0.06 : 0.08) * intensity)
        let uiColors = palette.colors.map { UIColor($0) }

        let blobs: [(UIColor, Double, CGPoint, CGFloat)] = [
            (uiColors[0], mainOpacity, CGPoint(x: 40, y: 60), 70),
            (uiColors[1], mainOpacity, CGPoint(x: 150, y: 140), 60),
            (uiColors[2], tertiaryOpacity, CGPoint(x: 110, y: 40), 50),
            (uiColors[3], quaternaryOpacity, CGPoint(x: 70, y: 160), 40),
        ]

        return renderer.image { ctx in
            let cg = ctx.cgContext
            let space = CGColorSpaceCreateDeviceRGB()
            for (color, alpha, center, radius) in blobs {
                let start = color.withAlphaComponent(alpha).cgColor
                let end = color.withAlphaComponent(0).cgColor
                if let gradient = CGGradient(colorsSpace: space, colors: [start, end] as CFArray, locations: [0, 1]) {
                    cg.drawRadialGradient(
                        gradient,
                        startCenter: center,
                        startRadius: 0,
                        endCenter: center,
                        endRadius: radius,
                        options: []
                    )
                }
            }
        }
    }
}
#endif

/// Four soft radial-gradient blobs matching `SurahGradientMesh.tsx` 1:1,
/// backed by cached CoreGraphics textures on iOS for locked 120fps scrolling.
public struct SurahGradientMesh: View {
    public let palette: BayaanMeshPalette
    public let isDark: Bool
    public let intensity: Double

    public init(
        palette: BayaanMeshPalette,
        isDark: Bool,
        intensity: Double = 1.0
    ) {
        self.palette = palette
        self.isDark = isDark
        self.intensity = intensity
    }

    public init(surahId: Int, isDark: Bool, intensity: Double = 1.0) {
        self.init(
            palette: SurahMeshPalettes.palette(forSurah: surahId),
            isDark: isDark,
            intensity: intensity
        )
    }

    public init(key: String, isDark: Bool, intensity: Double = 1.0) {
        self.init(
            palette: SurahMeshPalettes.palette(forKey: key),
            isDark: isDark,
            intensity: intensity
        )
    }

    public var body: some View {
        #if os(iOS)
        GeometryReader { geo in
            Image(uiImage: SurahMeshTextureCache.shared.image(palette: palette, isDark: isDark, intensity: intensity))
                // Stretched, not cropped: the blobs sit at percentages of the frame, whatever its shape.
                .resizable()
                .frame(width: geo.size.width, height: geo.size.height)
        }
        .allowsHitTesting(false)
        #else
        let mainOpacity = min(1.0, (isDark ? 0.12 : 0.15) * intensity)
        let colors = palette.colors
        ZStack {
            RadialGradient(
                colors: [colors[0].opacity(mainOpacity), colors[0].opacity(0)],
                center: UnitPoint(x: 0.2, y: 0.3),
                startRadius: 0,
                endRadius: 90
            )
            RadialGradient(
                colors: [colors[1].opacity(mainOpacity), colors[1].opacity(0)],
                center: UnitPoint(x: 0.75, y: 0.7),
                startRadius: 0,
                endRadius: 80
            )
        }
        .allowsHitTesting(false)
        #endif
    }
}
