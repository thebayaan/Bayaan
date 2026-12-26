import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - FilterModal Sheet (`develop-ref/components/browse/FilterModal.tsx` 1:1)

struct BrowseRecitersFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let engine: any BayaanEngineProtocol
    let availableChips: [AvailableRewayatChipModel]
    @Binding var selectedStyles: Set<RecitationStyleKind>
    @Binding var selectedRewayatChipKeys: Set<String>
    let onApply: () -> Void

    @State private var draftStyles: Set<RecitationStyleKind>
    @State private var draftRewayatChipKeys: Set<String>

    init(
        engine: any BayaanEngineProtocol,
        availableChips: [AvailableRewayatChipModel],
        selectedStyles: Binding<Set<RecitationStyleKind>>,
        selectedRewayatChipKeys: Binding<Set<String>>,
        onApply: @escaping () -> Void
    ) {
        self.engine = engine
        self.availableChips = availableChips
        self._selectedStyles = selectedStyles
        self._selectedRewayatChipKeys = selectedRewayatChipKeys
        self.onApply = onApply
        self._draftStyles = State(initialValue: selectedStyles.wrappedValue)
        self._draftRewayatChipKeys = State(initialValue: selectedRewayatChipKeys.wrappedValue)
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: BayaanScale.ms(22)) {
                    // 1. Recitation Styles (`FilterModal.tsx:47-51`: Mojawwad / Molim / Murattal)
                    VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
                        sectionHeader(BayaanLocalizedText.t(
                            engine,
                            "home:filters.recitationStyles",
                            language: language,
                            en: "Recitation Styles",
                            ar: "أساليب التلاوة"
                        ))
                        HStack(spacing: BayaanScale.ms(8)) {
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
                    }

                    // 2. Available Catalog Rewayat Chips (sourced strictly from Rust `availableRewayatChips`)
                    if !availableChips.isEmpty {
                        VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
                            sectionHeader(BayaanLocalizedText.t(
                                engine,
                                "home:filters.rewayatTypes",
                                language: language,
                                en: "Rewayat Types",
                                ar: "الروايات"
                            ))
                            let cols = [GridItem(.adaptive(minimum: 145), spacing: BayaanScale.ms(8))]
                            LazyVGrid(columns: cols, alignment: .leading, spacing: BayaanScale.ms(8)) {
                                ForEach(availableChips) { chip in
                                    let active = draftRewayatChipKeys.contains(chip.key)
                                    Button {
                                        if active {
                                            draftRewayatChipKeys.remove(chip.key)
                                        } else {
                                            draftRewayatChipKeys.insert(chip.key)
                                        }
                                    } label: {
                                        Text(language == .ar ? chip.labelAr : chip.labelEn)
                                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                                            .foregroundStyle(active ? theme.background : theme.text)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity)
                                            .padding(.horizontal, BayaanScale.ms(10))
                                            .frame(height: BayaanScale.ms(34))
                                            .background(
                                                active ? theme.text : theme.text.opacity(0.06),
                                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(active ? .isSelected : [])
                                    .accessibilityIdentifier("filter_rewayah_\(chip.key)")
                                }
                            }
                        }
                    }
                }
                .padding(BayaanScale.ms(20))
            }
            .background(theme.background.ignoresSafeArea())
            .background {
                // Escape closes the sheet without applying, like swiping it down.
                Button("") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
            .navigationTitle(BayaanLocalizedText.t(
                engine,
                "home:filters.title",
                language: language,
                en: "Filter Reciters",
                ar: "تصفية القرّاء"
            ))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(BayaanLocalizedText.t(
                        engine,
                        "common:actions.reset",
                        language: language,
                        en: "Reset",
                        ar: "إعادة تعيين"
                    )) {
                        draftStyles.removeAll()
                        draftRewayatChipKeys.removeAll()
                    }
                    .accessibilityIdentifier("browse_reciters_filter_reset")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(BayaanLocalizedText.t(
                        engine,
                        "common:actions.apply",
                        language: language,
                        en: "Apply",
                        ar: "تطبيق"
                    )) {
                        selectedStyles = draftStyles
                        selectedRewayatChipKeys = draftRewayatChipKeys
                        onApply()
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .accessibilityIdentifier("browse_reciters_filter_apply")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .bold, language: language))
            .foregroundStyle(theme.text)
    }

    private func toggleChip(
        title: String,
        active: Bool,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: language))
                .foregroundStyle(active ? theme.background : theme.text)
                .padding(.horizontal, BayaanScale.ms(14))
                .frame(height: BayaanScale.ms(34))
                .background(
                    active ? theme.text : theme.text.opacity(0.06),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}
