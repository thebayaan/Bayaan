import Foundation

extension MushafTextWeight {
    /// Width of the outline that thickens text of this size (`getArabicTextWeightStrokeWidth`,
    /// `utils/skiaTextWeight.ts`). It grows with the text, so the weight looks the same at every size.
    func strokeWidth(fontSize: CGFloat) -> CGFloat {
        switch self {
        case .normal: return 0
        case .medium: return max(0.25, fontSize * 0.015)
        case .bold: return max(0.45, fontSize * 0.028)
        }
    }
}
