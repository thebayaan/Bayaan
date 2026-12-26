import BayaanCoreModels
import SwiftUI

/// Sleep timer sheet (`5, 15, 30, 45, 60` min from Rust `sleepTimerPresets`, `End of Surah`,
/// live countdown & Turn Off, matching `SleepTimerSheet.tsx` & `audio_contract_reference.json`).
public struct SleepTimerSheet: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    @Environment(\.playerSheetDismissAction) private var sheetDismissAction

    public let player: BayaanAudioPlayer

    public init(player: BayaanAudioPlayer) {
        self.player = player
    }

    @MainActor
    private func closeSheet() {
        if let sheetDismissAction {
            sheetDismissAction()
        } else {
            dismiss()
        }
    }

    private var presets: SleepTimerPresetsModel {
        player.sleepTimerPresets
    }

    private var minuteOptions: [Int] {
        let rustMinutes = presets.presetMinutes.map(Int.init)
        return rustMinutes.isEmpty ? BayaanPlaybackConstants.sleepTimerOptionsMinutes : rustMinutes
    }

    private var localizationEngine: (any BayaanEngineProtocol)? {
        player.ambientMixer.localizationEngine
    }

    public var body: some View {
        PlayerFlushActionSheet(
            title: BayaanPlayerStudyL10n.t(
                "sheets:sleepTimer.title",
                engine: localizationEngine,
                language: language,
                en: "Sleep Timer",
                ar: "مؤقت النوم"
            )
        ) {
            VStack(spacing: BayaanScale.ms(20)) {
                if player.isSleepTimerActive {
                    Text(activeStatusText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                        .foregroundStyle(theme.text)
                        .monospacedDigit()
                        .padding(.horizontal, BayaanScale.ms(14))
                        .padding(.vertical, BayaanScale.ms(8))
                        .background(theme.text.opacity(0.07), in: Capsule())
                        .accessibilityIdentifier("sleep_timer_active_status")
                }

                let columns = [GridItem(.adaptive(minimum: BayaanScale.ms(100)), spacing: BayaanScale.ms(12))]
                LazyVGrid(columns: columns, spacing: BayaanScale.ms(12)) {
                    ForEach(minuteOptions, id: \.self) { minutes in
                        let isSelected = ListeningFormatting.isSleepTimerPresetSelected(
                            minutes: minutes,
                            player: player
                        )
                        Button {
                            player.setSleepTimer(minutes: minutes)
                            closeSheet()
                        } label: {
                            Text(
                                ListeningFormatting.sleepTimerMinuteOptionLabel(
                                    minutes,
                                    language: language,
                                    engine: localizationEngine
                                )
                            )
                                .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                                .foregroundStyle(isSelected ? theme.background : theme.text)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, BayaanScale.ms(10))
                                .background(
                                    isSelected ? theme.text : theme.text.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous)
                                )
                        }
                        .buttonStyle(BayaanPressScaleStyle())
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                        .accessibilityIdentifier("sleep_timer_option_\(minutes)")
                    }
                }

                if player.isSleepTimerActive {
                    Button {
                        player.cancelSleepTimer()
                        closeSheet()
                    } label: {
                        Text(
                            BayaanPlayerStudyL10n.t(
                                "sheets:sleepTimer.turnOff",
                                engine: localizationEngine,
                                language: language,
                                en: "Turn Off Timer",
                                ar: "إيقاف المؤقت"
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .padding(.horizontal, BayaanScale.ms(24))
                            .padding(.vertical, BayaanScale.ms(12))
                    }
                    .buttonStyle(BayaanPressScaleStyle())
                    .accessibilityIdentifier("sleep_timer_turn_off")
                }
            }
            .padding(.horizontal, BayaanScale.ms(20))
            .padding(.top, BayaanScale.ms(24))
            .padding(.bottom, BayaanScale.ms(40))
        }
    }

    private var activeStatusText: String {
        switch player.sleepTimerMode {
        case .off:
            return ""
        case .endOfSurah:
            return language == .ar
                ? "يتوقف عند نهاية السورة الحالية"
                : "Pauses at the end of current surah"
        case .countdown:
            let sec = player.sleepTimerRemainingSeconds ?? 0
            return ListeningFormatting.sleepTimerMenuTitle(
                mode: player.sleepTimerMode,
                remainingSeconds: sec,
                language: language,
                engine: localizationEngine
            )
        }
    }
}
