import CoreGraphics
import Foundation
import os
import SwiftUI

/// Pure-Swift SVG `d` path parser producing `SwiftUI.Path` in a 24x24 (or transformed) coordinate space.
///
/// Supports `M/m`, `L/l`, `H/h`, `V/v`, `C/c`, `S/s`, `Q/q`, `T/t`, `A/a`, and `Z/z`,
/// including W3C F.6.5/F.6.6 elliptical arc conversion to cubic Bézier segments.
/// Parsed paths are memoized in thread-safe caches so repeated SwiftUI renders are O(1).
public enum SVGPathParser {
    private struct ParsedKey: Hashable, Sendable {
        let d: String
        let scaleBits: UInt64
        let txBits: UInt64
        let tyBits: UInt64
        let mirrorBits: UInt64?
    }

    private struct PathCacheStorage: @unchecked Sendable {
        var raw: [String: Path] = [:]
        var parsed: [ParsedKey: Path] = [:]
    }

    private static let cacheLock = OSAllocatedUnfairLock(initialState: PathCacheStorage())

    public static func parse(
        _ d: String,
        scale: CGFloat = 1.0,
        tx: CGFloat = 0.0,
        ty: CGFloat = 0.0,
        mirrorXWidth: CGFloat? = nil
    ) -> Path {
        let key = ParsedKey(
            d: d,
            scaleBits: Double(scale).bitPattern,
            txBits: Double(tx).bitPattern,
            tyBits: Double(ty).bitPattern,
            mirrorBits: mirrorXWidth.map { Double($0).bitPattern }
        )
        if let cached = cacheLock.withLock({ $0.parsed[key] }) {
            return cached
        }
        var path = parseRaw(d)
        var transform = CGAffineTransform.identity
        if let mirrorWidth = mirrorXWidth {
            // Apply horizontal mirror inside raw coordinate space before scaling.
            let mirror = CGAffineTransform(translationX: mirrorWidth, y: 0).scaledBy(x: -1, y: 1)
            path = path.applying(mirror)
        }
        if scale != 1.0 || tx != 0.0 || ty != 0.0 {
            transform = CGAffineTransform(translationX: tx, y: ty).scaledBy(x: scale, y: scale)
            path = path.applying(transform)
        }
        let finalPath = path
        cacheLock.withLock { storage in
            if storage.parsed.count < 512 {
                storage.parsed[key] = finalPath
            }
        }
        return finalPath
    }

    public static func parseRaw(_ d: String) -> Path {
        if let cached = cacheLock.withLock({ $0.raw[d] }) {
            return cached
        }
        let path = parseRawUncached(d)
        cacheLock.withLock { storage in
            if storage.raw.count < 512 {
                storage.raw[d] = path
            }
        }
        return path
    }

    private static func parseRawUncached(_ d: String) -> Path {
        var path = Path()
        var scanner = ScannerState(d)

        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        var lastCubicControl: CGPoint?
        var lastQuadControl: CGPoint?
        var activeCommand: Character = " "

        while let token = scanner.nextCommandOrContinue(activeCommand: activeCommand) {
            let cmd = token.command
            let isRelative = cmd.isLowercase
            let upper = Character(cmd.uppercased())
            activeCommand = cmd

            switch upper {
            case "M":
                guard let x = scanner.nextNumber(), let y = scanner.nextNumber() else { break }
                let pt = isRelative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.move(to: pt)
                current = pt
                subpathStart = pt
                lastCubicControl = nil
                lastQuadControl = nil
                // Subsequent coordinate pairs after M/m are treated as implicit L/l
                activeCommand = isRelative ? "l" : "L"

            case "L":
                guard let x = scanner.nextNumber(), let y = scanner.nextNumber() else { break }
                let pt = isRelative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addLine(to: pt)
                current = pt
                lastCubicControl = nil
                lastQuadControl = nil

            case "H":
                guard let x = scanner.nextNumber() else { break }
                let pt = CGPoint(x: isRelative ? current.x + x : x, y: current.y)
                path.addLine(to: pt)
                current = pt
                lastCubicControl = nil
                lastQuadControl = nil

            case "V":
                guard let y = scanner.nextNumber() else { break }
                let pt = CGPoint(x: current.x, y: isRelative ? current.y + y : y)
                path.addLine(to: pt)
                current = pt
                lastCubicControl = nil
                lastQuadControl = nil

            case "C":
                guard let x1 = scanner.nextNumber(),
                      let y1 = scanner.nextNumber(),
                      let x2 = scanner.nextNumber(),
                      let y2 = scanner.nextNumber(),
                      let x = scanner.nextNumber(),
                      let y = scanner.nextNumber()
                else { break }
                let c1 = isRelative ? CGPoint(x: current.x + x1, y: current.y + y1) : CGPoint(x: x1, y: y1)
                let c2 = isRelative ? CGPoint(x: current.x + x2, y: current.y + y2) : CGPoint(x: x2, y: y2)
                let end = isRelative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addCurve(to: end, control1: c1, control2: c2)
                lastCubicControl = c2
                lastQuadControl = nil
                current = end

            case "S":
                guard let x2 = scanner.nextNumber(),
                      let y2 = scanner.nextNumber(),
                      let x = scanner.nextNumber(),
                      let y = scanner.nextNumber()
                else { break }
                let c1: CGPoint
                if let prev = lastCubicControl {
                    c1 = CGPoint(x: 2 * current.x - prev.x, y: 2 * current.y - prev.y)
                } else {
                    c1 = current
                }
                let c2 = isRelative ? CGPoint(x: current.x + x2, y: current.y + y2) : CGPoint(x: x2, y: y2)
                let end = isRelative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addCurve(to: end, control1: c1, control2: c2)
                lastCubicControl = c2
                lastQuadControl = nil
                current = end

            case "Q":
                guard let x1 = scanner.nextNumber(),
                      let y1 = scanner.nextNumber(),
                      let x = scanner.nextNumber(),
                      let y = scanner.nextNumber()
                else { break }
                let c1 = isRelative ? CGPoint(x: current.x + x1, y: current.y + y1) : CGPoint(x: x1, y: y1)
                let end = isRelative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addQuadCurve(to: end, control: c1)
                lastQuadControl = c1
                lastCubicControl = nil
                current = end

            case "T":
                guard let x = scanner.nextNumber(), let y = scanner.nextNumber() else { break }
                let c1: CGPoint
                if let prev = lastQuadControl {
                    c1 = CGPoint(x: 2 * current.x - prev.x, y: 2 * current.y - prev.y)
                } else {
                    c1 = current
                }
                let end = isRelative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addQuadCurve(to: end, control: c1)
                lastQuadControl = c1
                lastCubicControl = nil
                current = end

            case "A":
                guard let rx = scanner.nextNumber(),
                      let ry = scanner.nextNumber(),
                      let xAxisRotation = scanner.nextNumber(),
                      let largeArc = scanner.nextFlag(),
                      let sweep = scanner.nextFlag(),
                      let x = scanner.nextNumber(),
                      let y = scanner.nextNumber()
                else { break }
                let end = isRelative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                appendEllipticalArc(
                    to: &path,
                    from: current,
                    to: end,
                    rx: abs(rx),
                    ry: abs(ry),
                    xAxisRotationDegrees: xAxisRotation,
                    largeArc: largeArc,
                    sweep: sweep
                )
                current = end
                lastCubicControl = nil
                lastQuadControl = nil

            case "Z":
                path.closeSubpath()
                current = subpathStart
                lastCubicControl = nil
                lastQuadControl = nil

            default:
                break
            }
        }
        return path
    }

    // MARK: - W3C SVG Elliptical Arc -> Cubic Bézier

    private static func appendEllipticalArc(
        to path: inout Path,
        from p0: CGPoint,
        to p1: CGPoint,
        rx rxIn: CGFloat,
        ry ryIn: CGFloat,
        xAxisRotationDegrees: CGFloat,
        largeArc: Bool,
        sweep: Bool
    ) {
        if p0 == p1 { return }
        if rxIn == 0 || ryIn == 0 {
            path.addLine(to: p1)
            return
        }

        let phi = xAxisRotationDegrees * .pi / 180.0
        let cosPhi = cos(phi)
        let sinPhi = sin(phi)

        let dx2 = (p0.x - p1.x) / 2.0
        let dy2 = (p0.y - p1.y) / 2.0
        let x1p = cosPhi * dx2 + sinPhi * dy2
        let y1p = -sinPhi * dx2 + cosPhi * dy2

        var rx = rxIn
        var ry = ryIn
        let rxSq = rx * rx
        let rySq = ry * ry
        let x1pSq = x1p * x1p
        let y1pSq = y1p * y1p

        let lambda = x1pSq / rxSq + y1pSq / rySq
        if lambda > 1.0 {
            let scale = sqrt(lambda)
            rx *= scale
            ry *= scale
        }

        let rx2 = rx * rx
        let ry2 = ry * ry
        let num = max(0, rx2 * ry2 - rx2 * y1pSq - ry2 * x1pSq)
        let den = rx2 * y1pSq + ry2 * x1pSq
        let factor = den == 0 ? 0 : sqrt(num / den) * (largeArc == sweep ? -1.0 : 1.0)

        let cxp = factor * (rx * y1p / ry)
        let cyp = factor * (-ry * x1p / rx)

        let cx = cosPhi * cxp - sinPhi * cyp + (p0.x + p1.x) / 2.0
        let cy = sinPhi * cxp + cosPhi * cyp + (p0.y + p1.y) / 2.0

        func angleBetween(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
            let dot = ux * vx + uy * vy
            let len = sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy))
            guard len > 0 else { return 0 }
            let clamped = min(1.0, max(-1.0, dot / len))
            let ang = acos(clamped)
            return (ux * vy - uy * vx) < 0 ? -ang : ang
        }

        let vx1 = (x1p - cxp) / rx
        let vy1 = (y1p - cyp) / ry
        let vx2 = (-x1p - cxp) / rx
        let vy2 = (-y1p - cyp) / ry

        let theta1 = angleBetween(1, 0, vx1, vy1)
        var dTheta = angleBetween(vx1, vy1, vx2, vy2)

        if !sweep && dTheta > 0 {
            dTheta -= 2 * .pi
        } else if sweep && dTheta < 0 {
            dTheta += 2 * .pi
        }

        let segments = max(1, Int(ceil(abs(dTheta) / (.pi / 2.0))))
        let delta = dTheta / CGFloat(segments)

        for i in 0..<segments {
            let t1 = theta1 + CGFloat(i) * delta
            let t2 = t1 + delta
            let alpha = (4.0 / 3.0) * tan((t2 - t1) / 4.0)

            let x1 = cos(t1)
            let y1 = sin(t1)
            let x2 = cos(t2)
            let y2 = sin(t2)

            let c1x = x1 - alpha * y1
            let c1y = y1 + alpha * x1
            let c2x = x2 + alpha * y2
            let c2y = y2 - alpha * x2

            func mapPoint(_ ux: CGFloat, _ uy: CGFloat) -> CGPoint {
                let sx = rx * ux
                let sy = ry * uy
                return CGPoint(
                    x: cosPhi * sx - sinPhi * sy + cx,
                    y: sinPhi * sx + cosPhi * sy + cy
                )
            }

            let endPt = (i == segments - 1) ? p1 : mapPoint(x2, y2)
            path.addCurve(to: endPt, control1: mapPoint(c1x, c1y), control2: mapPoint(c2x, c2y))
        }
    }

    // MARK: - Tokenizer

    private struct ScannerState {
        private let chars: [Character]
        private var index: Int = 0

        init(_ string: String) {
            self.chars = Array(string)
        }

        private mutating func skipSeparators() {
            while index < chars.count {
                let c = chars[index]
                if c.isWhitespace || c == "," {
                    index += 1
                } else {
                    break
                }
            }
        }

        mutating func nextCommandOrContinue(activeCommand: Character) -> (command: Character, Void)? {
            skipSeparators()
            guard index < chars.count else { return nil }
            let c = chars[index]
            if c.isLetter {
                index += 1
                return (c, ())
            }
            guard activeCommand != " ", activeCommand != "Z", activeCommand != "z" else {
                index += 1
                return nil
            }
            return (activeCommand, ())
        }

        mutating func nextFlag() -> Bool? {
            skipSeparators()
            guard index < chars.count else { return nil }
            let c = chars[index]
            if c == "0" || c == "1" {
                index += 1
                return c == "1"
            }
            return nil
        }

        mutating func nextNumber() -> CGFloat? {
            skipSeparators()
            guard index < chars.count else { return nil }

            let start = index
            if chars[index] == "+" || chars[index] == "-" {
                index += 1
            }

            var hasDot = false
            var hasDigits = false
            while index < chars.count {
                let c = chars[index]
                if c.isNumber {
                    hasDigits = true
                    index += 1
                } else if c == "." && !hasDot {
                    hasDot = true
                    index += 1
                } else if (c == "e" || c == "E") && hasDigits {
                    index += 1
                    if index < chars.count && (chars[index] == "+" || chars[index] == "-") {
                        index += 1
                    }
                    while index < chars.count && chars[index].isNumber {
                        index += 1
                    }
                    break
                } else {
                    break
                }
            }

            guard hasDigits, let val = Double(String(chars[start..<index])) else {
                index = start
                return nil
            }
            return CGFloat(val)
        }
    }
}
