import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - FilterModal Sheet (`develop-ref/components/browse/FilterModal.tsx` 1:1)

/// The reciter filter with its own header and footer. The phone shows it as a panel over the lower part of
/// the window, the iPad as a sheet.
struct BrowseRecitersFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let engine: any BayaanEngineProtocol
    let availableChips: [AvailableRewayatChipModel]
    @Binding var selectedStyles: Set<RecitationStyleKind>
    @Binding var selectedRewayatChipKeys: Set<String>
    let isTablet: Bool
    let onApply: () -> Void

    @State private var footerWidth: CGFloat = 0
    @State private var draftStyles: Set<RecitationStyleKind>
    @State private var draftRewayatChipKeys: Set<String>

    init(
        engine: any BayaanEngineProtocol,
        availableChips: [AvailableRewayatChipModel],
        selectedStyles: Binding<Set<RecitationStyleKind>>,
        selectedRewayatChipKeys: Binding<Set<String>>,
        isTablet: Bool,
        onApply: @escaping () -> Void
    ) {
        self.engine = engine
        self.availableChips = availableChips
        self._selectedStyles = selectedStyles
        self._selectedRewayatChipKeys = selectedRewayatChipKeys
        self.isTablet = isTablet
        self.onApply = onApply
        self._draftStyles = State(initialValue: selectedStyles.wrappedValue)
        self._draftRewayatChipKeys = State(initialValue: selectedRewayatChipKeys.wrappedValue)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            divider
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // 1. Recitation Styles (`FilterModal.tsx:47-51`: Mojawwad / Molim / Murattal)
                    section(BayaanLocalizedText.t(
                        engine,
                        "home:filters.recitationStyles",
                        language: language,
                        en: "Recitation Styles",
                        ar: "أساليب التلاوة"
                    )) {
                        ForEach([RecitationStyleKind.mojawwad, .muallim, .murattal]) { style in
                            let active = draftStyles.contains(style)
                            toggleChip(
                                title: M5Formatting.localizedRecitationStyle(style, engine: engine, language: language),
                                active: active,
                                id: "filter_style_\(style.rawValue)"
                            ) {
                                if active { draftStyles.remove(style) }
                                else { draftStyles.insert(style) }
                            }
                        }
                    }

                    // 2. Available Catalog Rewayat Chips (sourced strictly from Rust `availableRewayatChips`)
                    if !availableChips.isEmpty {
                        section(BayaanLocalizedText.t(
                            engine,
                            "home:filters.rewayatTypes",
                            language: language,
                            en: "Rewayat Types",
                            ar: "الروايات"
                        )) {
                            ForEach(availableChips) { chip in
                                let active = draftRewayatChipKeys.contains(chip.key)
                                toggleChip(
                                    title: language == .ar ? chip.labelAr : chip.labelEn,
                                    active: active,
                                    id: "filter_rewayah_\(chip.key)"
                                ) {
                                    if active { draftRewayatChipKeys.remove(chip.key) }
                                    else { draftRewayatChipKeys.insert(chip.key) }
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, BayaanScale.ms(16))
            }
            divider
            footer
        }
        .background(theme.background)
        .background {
            // Escape closes the filter without applying, like its close button.
            Button("") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .accessibilityAction(.escape) { dismiss() }
    }

    private var header: some View {
        HStack {
            Text(BayaanLocalizedText.t(
                engine,
                "home:filters.title",
                language: language,
                en: "Filter Reciters",
                ar: "تصفية القرّاء"
            ))
            .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .semibold, language: language))
            .foregroundStyle(theme.text)
            .accessibilityAddTraits(.isHeader)

            Spacer()

            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: BayaanScale.ms(17), weight: .medium))
                    .foregroundStyle(theme.text)
                    .frame(width: BayaanScale.ms(44), height: BayaanScale.ms(44))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(BayaanLocalizedText.t(
                engine,
                "common:actions.close",
                language: language,
                en: "Close",
                ar: "إغلاق"
            ))
            .accessibilityIdentifier("browse_reciters_filter_close")
        }
        .padding(BayaanScale.ms(16))
    }

    private var divider: some View {
        Rectangle()
            .fill(theme.border.opacity(0.1))
            .frame(height: 1)
    }

    /// Reset takes a third of the row and Apply the rest. Reset changes only what is chosen here.
    private var footer: some View {
        let gap = BayaanScale.ms(8)
        let corner = RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
        return HStack(spacing: gap) {
            Button {
                draftStyles.removeAll()
                draftRewayatChipKeys.removeAll()
            } label: {
                Text(BayaanLocalizedText.t(
                    engine,
                    "common:actions.reset",
                    language: language,
                    en: "Reset",
                    ar: "إعادة تعيين"
                ))
                .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .medium, language: language))
                .foregroundStyle(theme.text)
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.ms(12))
                .overlay(corner.strokeBorder(theme.border.opacity(0.2), lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(width: footerWidth > gap ? (footerWidth - gap) / 3 : nil)
            .accessibilityIdentifier("browse_reciters_filter_reset")

            Button {
                selectedStyles = draftStyles
                selectedRewayatChipKeys = draftRewayatChipKeys
                onApply()
                dismiss()
            } label: {
                Text(BayaanLocalizedText.t(
                    engine,
                    "common:actions.apply",
                    language: language,
                    en: "Apply",
                    ar: "تطبيق"
                ))
                .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                .foregroundStyle(theme.background)
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.ms(12))
                .background(theme.text.opacity(0.9), in: corner)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("browse_reciters_filter_apply")
        }
        .onGeometryChange(for: CGFloat.self) { geo in
            geo.size.width
        } action: { width in
            footerWidth = width
        }
        .padding(BayaanScale.ms(16))
        // The phone's panel ends at the window's edge, the iPad's sheet does not.
        .padding(.bottom, isTablet ? BayaanScale.ms(20) : BayaanWindowInsets.shared.bottom + BayaanScale.ms(30))
    }

    private func section<Chips: View>(_ title: String, @ViewBuilder chips: () -> Chips) -> some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
            Text(title)
                .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .medium, language: language))
                .foregroundStyle(theme.text)
            RtlFlowLayout(horizontalSpacing: BayaanScale.ms(8), verticalSpacing: BayaanScale.ms(8)) {
                chips()
            }
        }
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.vertical, BayaanScale.ms(12))
    }

    private func toggleChip(
        title: String,
        active: Bool,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
        return Button(action: action) {
            Text(title)
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: active ? .medium : .regular, language: language))
                .foregroundStyle(active ? theme.text : theme.textSecondary)
                .padding(.horizontal, BayaanScale.ms(12))
                .padding(.vertical, BayaanScale.ms(8))
                .background(active ? theme.text.opacity(0.1) : theme.card.opacity(0.5), in: shape)
                .overlay(shape.strokeBorder(active ? theme.text.opacity(0.2) : theme.border.opacity(0.1), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}
