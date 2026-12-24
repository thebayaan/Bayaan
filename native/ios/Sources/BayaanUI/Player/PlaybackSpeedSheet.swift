import BayaanCoreModels
import SwiftUI

/// Speed selector sheet (`0.5x`–`2.0x`, sourced from Rust `playbackSpeedPresets`, matching `PlaybackSpeedSheet.tsx`).
public struct PlaybackSpeedSheet: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    @Environment(\.playerSheetDismissAction) private var sheetDismissAction

    public let player: BayaanAudioPlayer
    public let engine: any BayaanEngineProtocol

    public init(player: BayaanAudioPlayer, engine: any BayaanEngineProtocol) {
        self.player = player
        self.engine = engine
    }

    @MainActor
    private func closeSheet() {
        if let sheetDismissAction {
            sheetDismissAction()
        } else {
            dismiss()
        }
    }

    private var presets: PlaybackSpeedPresetsModel {
        player.playbackSpeedPresets
    }

    private var speedOptions: [Float] {
        presets.options.isEmpty ? BayaanPlaybackConstants.playbackSpeeds : presets.options
    }

    public var body: some View {
        PlayerFlushActionSheet(
            title: BayaanPlayerStudyL10n.t(
                "sheets:playbackSpeed.title",
                engine: engine,
                language: language,
                en: "Playback Speed",
                ar: "سرعة التشغيل"
            )
        ) {
            VStack(spacing: BayaanScale.ms(12)) {
                let columns = [GridItem(.adaptive(minimum: BayaanScale.ms(84)), spacing: BayaanScale.ms(12))]
                LazyVGrid(columns: columns, spacing: BayaanScale.ms(12)) {
                    ForEach(speedOptions, id: \.self) { speed in
                        let selected = abs(player.playbackState.playbackRate - speed) < 0.01
                        Button {
                            player.setPlaybackRate(speed)
                            closeSheet()
                        } label: {
                            Text(ListeningFormatting.formattedSpeedOption(speed, engine: engine, language: language))
                                .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                                .foregroundStyle(selected ? theme.background : theme.text)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, BayaanScale.ms(10))
                                .padding(.horizontal, BayaanScale.ms(12))
                                .background(
                                    selected ? theme.text : theme.text.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous)
                                )
                        }
                        .buttonStyle(BayaanPressScaleStyle())
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("speed_sheet_option_\(Self.canonicalKey(speed))")
                    }
                }
            }
            .padding(.horizontal, BayaanScale.ms(20))
            .padding(.top, BayaanScale.ms(24))
            .padding(.bottom, BayaanScale.ms(40))
        }
    }

    public static func formattedSpeed(_ rate: Float, engine: any BayaanEngineProtocol) -> String {
        ListeningFormatting.formattedSpeed(rate, language: engine.currentLanguage())
    }

    private static func canonicalKey(_ rate: Float) -> String {
        let rounded = (Double(rate) * 100.0).rounded() / 100.0
        var raw = String(format: "%.2f", rounded)
        while raw.contains(".") && (raw.hasSuffix("0") || raw.hasSuffix(".")) {
            raw.removeLast()
        }
        return raw
    }
}
