import BayaanCoreModels
import SwiftUI

/// Exact 1:1 port of `origin/develop/components/settings/ThemePicker.tsx`:
/// 3 equal-width buttons (`Light`, `Dark`, `Auto`) with `SunIcon`, `MoonIcon`, `AutoThemeIcon`,
/// `gap: ms(8)`, `paddingVertical: ms(12)`, `borderRadius: ms(12)`, `1pt` border (`padding(1)`
/// RN Yoga outer expansion), active fill `text@10%` / border `text@15%`, inactive fill `text@4%` /
/// border `text@6%`, light haptic on mode change, and the Reading Theme saved for the new mode.
public struct ThemePickerView: View {
    @Environment(\.bayaanTheme) private var theme

    @Bindable public var settingsStore: AppSettingsStore
    @Binding public var themeMode: BayaanThemeMode

    private struct OptionSpec: Identifiable {
        let mode: BayaanAppearanceSegment
        let icon: SettingsVectorIconKind
        let i18nKey: String
        let fallback: String
        let arFallback: String

        var id: String { mode.rawValue }
    }

    private static let options: [OptionSpec] = [
        OptionSpec(mode: .light, icon: .sun, i18nKey: "settings:themePicker.light", fallback: "Light", arFallback: "فاتح"),
        OptionSpec(mode: .dark, icon: .moon, i18nKey: "settings:themePicker.dark", fallback: "Dark", arFallback: "داكن"),
        OptionSpec(mode: .system, icon: .autoTheme, i18nKey: "settings:themePicker.system", fallback: "Auto", arFallback: "تلقائي"),
    ]

    public init(settingsStore: AppSettingsStore, themeMode: Binding<BayaanThemeMode>) {
        self.settingsStore = settingsStore
        self._themeMode = themeMode
    }

    public var body: some View {
        HStack(spacing: BayaanScale.ms(8)) {
            ForEach(Self.options) { option in
                optionButton(option)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings_theme_picker")
    }

    private func optionButton(_ option: OptionSpec) -> some View {
        let isActive = settingsStore.appearanceMode == option.mode
        let label = settingsStore.translateLocalized(
            option.i18nKey,
            fallback: settingsStore.language == .ar ? option.arFallback : option.fallback
        )
        let iconColor = isActive ? theme.text : theme.text.opacity(0.35)
        let labelColor = isActive ? theme.text.opacity(0.85) : theme.text.opacity(0.35)
        let bgColor = isActive ? theme.text.opacity(0.10) : theme.text.opacity(0.04)
        let borderColor = isActive ? theme.text.opacity(0.15) : theme.text.opacity(0.06)
        let radius = BayaanScale.ms(12)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        return Button {
            guard option.mode != settingsStore.appearanceMode else { return }
            SettingsHaptics.light(enabled: settingsStore.hapticsEnabled)
            let resolved = settingsStore.setAppearanceMode(
                option.mode,
                systemIsDark: BayaanAppearanceController.shared.currentSystemIsDark()
            )
            themeMode = resolved.themeMode
        } label: {
            VStack(spacing: BayaanScale.ms(6)) {
                SettingsVectorIconView(
                    option.icon,
                    size: BayaanScale.ms(20),
                    color: iconColor
                )
                Text(label)
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(11.5),
                        weight: isActive ? .semibold : .medium,
                        language: settingsStore.language
                    ))
                    .foregroundStyle(labelColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, BayaanScale.ms(12))
            .padding(1)
            .background(bgColor, in: shape)
            .overlay(shape.strokeBorder(borderColor, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(SettingsRowPressStyle(pressedColor: isActive ? Color.clear : theme.text.opacity(0.06)))
        .clipShape(shape)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
        .accessibilityIdentifier("settings_theme_picker_\(option.mode.rawValue)")
    }
}
