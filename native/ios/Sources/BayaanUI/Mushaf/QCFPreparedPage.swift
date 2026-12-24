import BayaanCoreModels
import CoreGraphics
import CoreText
import Foundation

// MARK: - Precomputed Off-Main-Thread QCF Layout & 24-Entry LRU Cache

/// Pre-resolved single QCF word ready for O(1) hit-testing and batched `CTFontDrawGlyphs`.
public struct QCFPreparedWord: @unchecked Sendable {
    public let word: QcfWordModel
    public let x: CGFloat
    public let width: CGFloat
    public let glyphs: [CGGlyph]
    public let positions: [CGPoint]
    public let wordKey: String

    public init(word: QcfWordModel, x: CGFloat, width: CGFloat, glyphs: [CGGlyph], positions: [CGPoint]) {
        self.word = word
        self.x = x
        self.width = width
        self.glyphs = glyphs
        self.positions = positions
        self.wordKey = "\(word.surah):\(word.ayah):\(word.position)"
    }
}

/// Pre-resolved Surah header ornament & calligraphic name glyphs computed OFF-main.
public struct QCFPreparedSurahBanner: @unchecked Sendable {
    /// How far the frame and the name sit down in the line's slot.
    public let topInset: CGFloat
    public let dividerFont: CTFont?
    public let dividerGlyph: CGGlyph
    public let dividerOffset: CGPoint
    public let nameFont: CTFont?
    public let nameGlyph: CGGlyph
    public let nameOffset: CGPoint
}

/// Pre-resolved single QCF line (Surah banner, Basmala, or Ayah line with precomputed CTFonts & glyphs).
public struct QCFPreparedLine: @unchecked Sendable {
    public let lineIndex: Int
    public let lineNumber: UInt8
    public let lineType: MushafLineType
    public let surahNumber: UInt16?
    public let yTop: CGFloat
    public let height: CGFloat
    public let baseline: CGFloat
    public let fontSize: CGFloat
    public let primaryDrawFont: CTFont?
    public let monoDrawFont: CTFont?
    public let preparedBanner: QCFPreparedSurahBanner?
    public let words: [QCFPreparedWord]
}

/// Precomputed off-main-thread geometry + CoreText glyph tables for one QCF page at a viewport size.
public struct QCFPreparedPageSnapshot: @unchecked Sendable {
    public let cacheKey: String
    public let pageNumber: UInt16
    public let variant: QcfFontVariantKind
    public let hasMonoOverrideFont: Bool
    public let contentWidth: CGFloat
    public let contentHeight: CGFloat
    public let lineLeft: CGFloat
    public let lineWidth: CGFloat
    public let lines: [QCFPreparedLine]
}

/// Thread-safe 24-entry LRU cache of off-main-thread prepared QCF page snapshots.
public final class QCFPreparedLayoutCache: @unchecked Sendable {
    public static let shared = QCFPreparedLayoutCache()
    public static let capacity = 24

    private let lock = NSLock()
    private var entries: [String: QCFPreparedPageSnapshot] = [:]
    private var lruOrder: [String] = []

    private init() {}

    public func get(_ key: String) -> QCFPreparedPageSnapshot? {
        lock.withLock {
            guard let snap = entries[key] else { return nil }
            if let idx = lruOrder.firstIndex(of: key) {
                lruOrder.remove(at: idx)
            }
            lruOrder.append(key)
            return snap
        }
    }

    public func put(_ snapshot: QCFPreparedPageSnapshot) {
        lock.withLock {
            let key = snapshot.cacheKey
            entries[key] = snapshot
            if let idx = lruOrder.firstIndex(of: key) {
                lruOrder.remove(at: idx)
            }
            lruOrder.append(key)
            while lruOrder.count > Self.capacity {
                let oldest = lruOrder.removeFirst()
                entries.removeValue(forKey: oldest)
            }
        }
    }

    public func clear() {
        lock.withLock {
            entries.removeAll(keepingCapacity: false)
            lruOrder.removeAll(keepingCapacity: false)
        }
    }
}

// MARK: - Touches

extension QCFPreparedPageSnapshot {
    /// The ayah line whose slot holds `y`.
    func textLine(atY y: CGFloat) -> QCFPreparedLine? {
        let bounds = lines.map {
            MushafPageGeometry.LineBounds(yTop: $0.yTop, height: $0.height, isText: $0.lineType == .ayah)
        }
        return MushafPageGeometry.textLine(atY: y, in: bounds).map { lines[$0] }
    }

    /// The word under a touch (`qcfWordAt`, `QCFPageLayout.ts`): the nearest one on the line `point` is on,
    /// or nil off the text.
    func word(at point: CGPoint) -> QCFPreparedWord? {
        guard let line = textLine(atY: point.y) else { return nil }
        let boxes = line.words.map { $0.x...($0.x + max(0, $0.width)) }
        let slack = MushafPageGeometry.qcfWordSlack(words: boxes, fontSize: line.fontSize)
        return MushafPageGeometry.nearestWord(toX: point.x, in: boxes, slack: slack).map { line.words[$0] }
    }
}
