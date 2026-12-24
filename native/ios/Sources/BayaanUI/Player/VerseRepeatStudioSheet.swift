import BayaanCoreModels
import SwiftUI

/// Verse A-B Repeat Studio sheet (`MushafRepeatOptionsSheet.tsx` 1:1):
/// Single-verse / A-B Range steppers, Speed chips, Per-Verse repeat (`1x / 2x / 3x / Loop`),
/// Whole Range repeat (`1x / 2x / 3x / Loop`) & Start/Stop CTA.
public struct VerseRepeatStudioSheet: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    @Environment(\.playerSheetDismissAction) private var sheetDismissAction

    public let player: BayaanAudioPlayer
    public let engine: any BayaanEngineProtocol

    @State private var config: VerseRepeatStudioConfig

    private let repeatValues = [1, 2, 3, 0]

    public init(
        player: BayaanAudioPlayer,
        engine: any BayaanEngineProtocol,
        initialSurah: UInt16? = nil,
        initialFromAyah: UInt16? = nil,
        initialToAyah: UInt16? = nil
    ) {
        self.player = player
        self.engine = engine

        let surah = initialSurah
            ?? player.activeVerseKey?.surah
            ?? player.playbackState.currentTrack?.surah
            ?? 1
        let range = Self.initialRange(
            surah: surah,
            fromAyah: initialFromAyah,
            toAyah: initialToAyah,
            activeVerse: player.activeVerseKey,
            studio: player.repeatStudio
        )
        self._config = State(
            initialValue: VerseRepeatStudioConfig(
                surahNumber: surah,
                fromAyah: range.from,
                toAyah: range.to,
                verseRepeatCount: player.repeatStudio.verseRepeatCount,
                rangeRepeatCount: player.repeatStudio.rangeRepeatCount,
                rate: player.playbackState.playbackRate,
                isActive: player.repeatStudio.isActive
            )
        )
    }

    /// The range of a running studio on this surah, else the single verse being recited.
    static func initialRange(
        surah: UInt16,
        fromAyah: UInt16?,
        toAyah: UInt16?,
        activeVerse: VerseKey?,
        studio: VerseRepeatStudioConfig
    ) -> (from: UInt16, to: UInt16) {
        let lastAyah = max(UInt16(1), QuranCatalog.verseCount(forSurah: surah))
        let runningStudio = fromAyah == nil && studio.isActive && studio.surahNumber == surah ? studio : nil
        let activeAyah = activeVerse?.surah == surah ? activeVerse?.ayah : nil
        let from = min(max(1, fromAyah ?? runningStudio?.fromAyah ?? activeAyah ?? 1), lastAyah)
        let to = min(max(from, toAyah ?? runningStudio?.toAyah ?? from), lastAyah)
        return (from, to)
    }

    /// Repeating verses needs their timings (`TimestampFetchService.ts` `hasSurah`). Timings that have not
    /// arrived yet count: the repeat waits for them.
    @MainActor
    static func canRepeat(
        surah: UInt16,
        player: BayaanAudioPlayer,
        engine: any BayaanEngineProtocol
    ) -> Bool {
        if player.mushafState.active {
            return player.mushafState.numberingMode != .disabled
        }
        guard let track = player.playbackState.currentTrack else { return true }
        let isLoaded = track.surah == surah
        if isLoaded {
            if player.currentSurahMapping?.mode == .disabled { return false }
            if !player.currentSurahTimestamps.isEmpty { return true }
        }
        // Without a rewayah the track is an upload or a dhikr; another surah then plays from the default reciter.
        guard let rewayahId = track.rewayahId, !rewayahId.isEmpty else { return !isLoaded }
        if engine.timestampsIsSurahCachedLocally(rewayatId: rewayahId, surah: surah) { return true }
        guard let reciterId = track.reciterId,
              let reciter = try? engine.reciter(id: reciterId),
              let stream = reciter.rewayat.first(where: { $0.id == rewayahId })
        else { return false }
        return stream.hasTimestamps
            && (stream.timestampsSurahList.isEmpty || stream.timestampsSurahList.contains(surah))
    }

    /// Widens a single verse to two; the last verse can only grow backwards.
    static func widenedRange(from: UInt16, to: UInt16, totalVerses: UInt16) -> (from: UInt16, to: UInt16) {
        guard to <= from else { return (from, to) }
        return from < totalVerses ? (from, from + 1) : (max(1, totalVerses - 1), totalVerses)
    }

    @MainActor
    private func closeSheet() {
        if let sheetDismissAction {
            sheetDismissAction()
        } else {
            dismiss()
        }
    }

    private var speedOptions: [Float] {
        let presets = player.playbackSpeedPresets.options
        return presets.isEmpty ? BayaanPlaybackConstants.playbackSpeeds : presets
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    public var body: some View {
        let totalVerses = max(UInt16(1), QuranCatalog.verseCount(forSurah: config.surahNumber))
        let surahName = (try? engine.surah(number: config.surahNumber)).map {
            M5Formatting.surahDisplayName($0, language: language)
        } ?? BayaanPlayerStudyL10n.surahNumberLabel(config.surahNumber, engine: engine, language: language)
        let rangeRaw = config.fromAyah == config.toAyah
            ? "\(config.surahNumber):\(config.fromAyah)"
            : "\(config.surahNumber):\(config.fromAyah)–\(config.toAyah)"
        let refText = "\(surahName) \(ListeningFormatting.localizeDigits(rangeRaw, language: language))"
        let isSingleVerse = config.fromAyah == config.toAyah
        let canRepeat = Self.canRepeat(surah: config.surahNumber, player: player, engine: engine)

        PlayerFlushActionSheet(
            title: tr("sheets:repeat.title", en: "Repeat Settings", ar: "إعدادات التكرار"),
            subtitle: refText,
            fixedHeightFraction: 0.82,
            usesScrollFallback: false
        ) {
            VStack(spacing: 0) {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        // Single-Verse vs A-B Range Quick Mode
                        HStack(spacing: 8) {
                            chipButton(
                                title: language == .ar ? "آية واحدة" : "Single Verse",
                                active: isSingleVerse,
                                identifier: "repeat_mode_single"
                            ) {
                                config.toAyah = config.fromAyah
                            }
                            chipButton(
                                title: tr("sheets:repeat.verseRange", en: "Verse range", ar: "نطاق الآيات"),
                                active: !isSingleVerse,
                                identifier: "repeat_mode_range"
                            ) {
                                let widened = Self.widenedRange(
                                    from: config.fromAyah,
                                    to: config.toAyah,
                                    totalVerses: totalVerses
                                )
                                config.fromAyah = widened.from
                                config.toAyah = widened.to
                            }
                        }

                        // Verse Range Steppers
                        VStack(alignment: .leading, spacing: 10) {
                            sectionLabel(tr("sheets:repeat.verseRange", en: "Verse range", ar: "نطاق الآيات"))
                            rangeStepperRow(
                                label: tr("sheets:repeat.from", en: "From", ar: "من"),
                                value: config.fromAyah,
                                canDecrement: config.fromAyah > 1,
                                canIncrement: config.fromAyah < config.toAyah,
                                minusId: "repeat_from_minus",
                                plusId: "repeat_from_plus",
                                onDecrement: { config.fromAyah = max(1, config.fromAyah - 1) },
                                onIncrement: { config.fromAyah = min(config.toAyah, config.fromAyah + 1) }
                            )
                            rangeStepperRow(
                                label: tr("sheets:repeat.to", en: "To", ar: "إلى"),
                                value: config.toAyah,
                                canDecrement: config.toAyah > config.fromAyah,
                                canIncrement: config.toAyah < totalVerses,
                                minusId: "repeat_to_minus",
                                plusId: "repeat_to_plus",
                                onDecrement: { config.toAyah = max(config.fromAyah, config.toAyah - 1) },
                                onIncrement: { config.toAyah = min(totalVerses, config.toAyah + 1) }
                            )
                        }

                        // Playback Speed — horizontally scrollable so 7 speed chips never squeeze on narrow widths
                        VStack(alignment: .leading, spacing: 10) {
                            sectionLabel(tr("sheets:repeat.playSpeed", en: "Play speed", ar: "سرعة التشغيل"))
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(speedOptions, id: \.self) { speed in
                                        let active = abs(config.rate - speed) < 0.01
                                        speedChipButton(
                                            title: ListeningFormatting.formattedSpeedOption(speed, engine: engine, language: language),
                                            active: active,
                                            identifier: "repeat_speed_\(speed)"
                                        ) {
                                            config.rate = speed
                                            player.setPlaybackRate(speed)
                                        }
                                    }
                                }
                                .padding(.vertical, 1)
                            }
                        }

                        // Each Verse Repeat (`1 time`, `2 times`, `3 times`, `Loop`)
                        VStack(alignment: .leading, spacing: 10) {
                            sectionLabel(tr("sheets:repeat.eachVerse", en: "Play each verse", ar: "تكرار كل آية"))
                            HStack(spacing: 8) {
                                ForEach(repeatValues, id: \.self) { value in
                                    chipButton(
                                        title: repeatLabel(value),
                                        active: config.verseRepeatCount == value,
                                        identifier: "repeat_verse_\(value)"
                                    ) {
                                        config.verseRepeatCount = value
                                    }
                                }
                            }
                        }

                        // Whole Range Repeat (`1 time`, `2 times`, `3 times`, `Loop`)
                        VStack(alignment: .leading, spacing: 10) {
                            sectionLabel(tr("sheets:repeat.range", en: "Play the range", ar: "تكرار النطاق"))
                            HStack(spacing: 8) {
                                ForEach(repeatValues, id: \.self) { value in
                                    chipButton(
                                        title: repeatLabel(value),
                                        active: config.rangeRepeatCount == value,
                                        identifier: "repeat_range_\(value)"
                                    ) {
                                        config.rangeRepeatCount = value
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 18)
                }

                if !canRepeat {
                    timingsUnavailableNotice
                }

                // Sticky Footer CTA
                HStack(spacing: 12) {
                    if player.repeatStudio.isActive {
                        Button {
                            player.stopVerseRepeatStudio()
                            closeSheet()
                        } label: {
                            Text(tr("reader:toolbar.stop", en: "Stop", ar: "إيقاف"))
                                .font(BayaanFont.ui(size: 15, weight: .bold, language: language))
                                .foregroundStyle(theme.error)
                                .frame(height: 52)
                                .padding(.horizontal, 20)
                                .background(theme.error.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(BayaanPressScaleStyle())
                        .accessibilityIdentifier("repeat_studio_stop_button")
                    }

                    Button {
                        player.startVerseRepeatStudio(config)
                        closeSheet()
                    } label: {
                        HStack(spacing: 8) {
                            BayaanIconView(.play, size: 16, color: theme.background)
                            Text(tr("sheets:repeat.start", en: "Start", ar: "ابدأ"))
                                .font(BayaanFont.ui(size: 16, weight: .bold, language: language))
                                .foregroundStyle(theme.background)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(theme.text, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(BayaanPressScaleStyle())
                    .disabled(!canRepeat)
                    .opacity(canRepeat ? 1.0 : 0.4)
                    .accessibilityIdentifier("repeat_studio_start_button")
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .overlay(alignment: .top) {
                    Rectangle().fill(theme.text.opacity(0.10)).frame(height: 0.5)
                }
            }
        }
    }

    private var timingsUnavailableNotice: some View {
        Text(MushafPlaybackErrorCode.verseTimingUnavailable.localizedMessage(engine: engine, language: language))
            .font(BayaanFont.ui(size: 13, weight: .medium, language: language))
            .foregroundStyle(theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
            .accessibilityIdentifier("repeat_studio_unavailable")
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
            .foregroundStyle(theme.textSecondary)
    }

    private func rangeStepperRow(
        label: String,
        value: UInt16,
        canDecrement: Bool,
        canIncrement: Bool,
        minusId: String,
        plusId: String,
        onDecrement: @escaping () -> Void,
        onIncrement: @escaping () -> Void
    ) -> some View {
        HStack {
            Text(label)
                .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                .foregroundStyle(theme.text)
            Spacer()
            HStack(spacing: 12) {
                stepperCircle(symbol: "−", disabled: !canDecrement, identifier: minusId, action: onDecrement)
                Text(ListeningFormatting.localizeDigits("\(value)", language: language))
                    .font(BayaanFont.ui(size: 15, weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .monospacedDigit()
                    .frame(minWidth: 28)
                stepperCircle(symbol: "+", disabled: !canIncrement, identifier: plusId, action: onIncrement)
            }
        }
    }

    private func stepperCircle(
        symbol: String,
        disabled: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(symbol)
                .font(BayaanFont.ui(size: 16, weight: .bold, language: language))
                .foregroundStyle(disabled ? theme.text.opacity(0.20) : theme.text)
                .frame(width: 32, height: 32)
                .background(theme.text.opacity(0.06), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1.0)
        .accessibilityIdentifier(identifier)
    }

    private func speedChipButton(
        title: String,
        active: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                .foregroundStyle(active ? theme.background : theme.text)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .frame(minWidth: 52)
                .background(
                    active ? theme.text : theme.text.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                )
        }
        .buttonStyle(BayaanPressScaleStyle())
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private func chipButton(
        title: String,
        active: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(BayaanFont.ui(size: 12.5, weight: .semibold, language: language))
                .foregroundStyle(active ? theme.background : theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.70)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    active ? theme.text : theme.text.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                )
        }
        .buttonStyle(BayaanPressScaleStyle())
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private func repeatLabel(_ value: Int) -> String {
        if value == 0 {
            return tr("sheets:repeat.loop", en: "Loop", ar: "بلا توقف")
        }
        return BayaanPlayerStudyL10n.tPlural(
            "sheets:repeat.times",
            count: value,
            engine: engine,
            language: language,
            enOne: "{{count}} time",
            enOther: "{{count}} times",
            arZero: "{{count}} مرة",
            arOne: "مرة",
            arTwo: "مرتان",
            arFew: "{{count}} مرات",
            arMany: "{{count}} مرة",
            arOther: "{{count}} مرة"
        )
    }
}
