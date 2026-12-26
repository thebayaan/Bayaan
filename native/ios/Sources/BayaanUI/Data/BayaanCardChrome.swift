import BayaanCoreModels
import SwiftUI

/// Exact `12pt` SemiBold section header (`theme.text @ 55%`, `16pt` start inset, `8pt` bottom gap).
public struct BayaanSectionHeader: View {
    @Environment(\.bayaanPalette) private var palette
    private let title: String
    private let trailingTitle: String?
    private let onTrailingTap: (() -> Void)?

    public init(_ title: String, trailingTitle: String? = nil, onTrailingTap: (() -> Void)? = nil) {
        self.title = title
        self.trailingTitle = trailingTitle
        self.onTrailingTap = onTrailingTap
    }

    public var body: some View {
        HStack {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.primaryText.opacity(0.55))
            Spacer()
            if let trailingTitle, let onTrailingTap {
                Button(trailingTitle, action: onTrailingTap)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.primaryAccent)
            }
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 8)
    }
}

/// Hairline `0.5pt` divider inset past leading icon (`53pt`) or artwork (`76pt`).
public struct BayaanCardDivider: View {
    @Environment(\.bayaanPalette) private var palette
    private let leadingInset: CGFloat

    public init(leadingInset: CGFloat = 53) {
        self.leadingInset = leadingInset
    }

    public var body: some View {
        Rectangle()
            .fill(palette.primaryText.opacity(0.14))
            .frame(height: 0.5)
            .padding(.leading, leadingInset)
            .padding(.trailing, 16)
    }
}
