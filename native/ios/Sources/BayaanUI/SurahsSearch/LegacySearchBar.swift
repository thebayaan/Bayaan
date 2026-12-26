import SwiftUI

/// The search field RN draws itself where there is no Liquid Glass (`app/(tabs)/(b.search)/index.tsx`).
struct LegacySearchBar: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    @Binding var text: String
    /// Stays on when the keyboard closes; only Cancel ends the search.
    @Binding var isActive: Bool
    /// A new value puts the cursor in the field.
    let focusRequest: Int
    let placeholder: String
    let cancelTitle: String
    let clearTitle: String

    @FocusState private var isFocused: Bool

    /// iOS 26 and macOS keep the system's search field.
    static var isUsed: Bool {
        #if os(iOS)
        if #available(iOS 26.0, *) { return false }
        return true
        #else
        return false
        #endif
    }

    var body: some View {
        HStack(spacing: BayaanScale.ms(10)) {
            field
            if isActive {
                Button(cancelTitle) {
                    text = ""
                    isActive = false
                    isFocused = false
                }
                .buttonStyle(.plain)
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                .foregroundStyle(theme.text)
                .accessibilityIdentifier("search_cancel")
            }
        }
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.top, BayaanScale.ms(12))
        .padding(.bottom, BayaanScale.ms(8))
        .onChange(of: isFocused) { _, focused in
            if focused { isActive = true }
        }
        .onChange(of: focusRequest) { _, _ in
            isFocused = true
        }
    }

    private var field: some View {
        HStack(spacing: BayaanScale.ms(8)) {
            M5FeatherIconView(.search, size: BayaanScale.ms(18), color: theme.text.opacity(0.4))
                .accessibilityHidden(true)
            TextField(
                "",
                text: $text,
                prompt: Text(placeholder).foregroundStyle(theme.text.opacity(0.35))
            )
            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .regular, language: language))
            .foregroundStyle(theme.text)
            .focused($isFocused)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .accessibilityLabel(placeholder)
            .accessibilityAddTraits(.isSearchField)
            .accessibilityIdentifier("search_field")
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    M5FeatherIconView(.x, size: BayaanScale.ms(16), color: theme.text.opacity(0.4))
                        .padding(8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(-8)
                .accessibilityLabel(clearTitle)
                .accessibilityIdentifier("search_clear")
            }
        }
        .padding(.horizontal, BayaanScale.ms(12))
        .frame(height: BayaanScale.ms(42))
        .background(theme.text.opacity(0.06), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12)))
        .contentShape(Rectangle())
        .onTapGesture { isFocused = true }
    }
}
