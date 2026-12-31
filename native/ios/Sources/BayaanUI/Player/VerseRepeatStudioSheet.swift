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
    /// The picked verses in the numbers of the shown mushaf. `config` takes their Hafs verses on Start.
    @State private var fromAyah: UInt16
    @State private var toAyah: UInt16
    @State private var numbering: PlaybackRangeNumbering

    private let repeatValues = [1, 2, 3, 0]

    public init(
        player: BayaanAudioPlayer,
        engine: any BayaanEngineProtocol,
        initialSurah: UInt16? = nil,
        initialFromAyah: UInt16? = nil,
        initialToAyah: UInt16? = nil,
        rewayah: RewayahId? = nil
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

        let shown = rewayah ?? player.resolvedRewayah(for: player.playbackState.currentTrack).rewayah
        let numbering = PlaybackRangeNumbering(rewayah: shown, engine: engine)
        let mapped = player.currentMappedAyah
        let isRecited = mapped?.surah == surah && mapped?.primaryHafsAyah == range.from
        // A running repeat reopens on the verses it was started with.
        let studio = player.repeatStudio
        let isRunning = initialFromAyah == nil && studio.isActive && studio.surahNumber == surah
        let running = isRunning ? Self.unitRange(of: studio, numbering: numbering) : nil
        let picked = running ?? Self.pickerRange(
            surah: surah,
            hafs: range,
            recitedEntry: isRecited ? mapped?.entryAyah : nil,
            numbering: numbering
        )
        self._fromAyah = State(initialValue: picked.from)
        self._toAyah = State(initialValue: picked.to)
        self._numbering = State(initialValue: numbering)
    }

    /// The picker's numbers of a range given in verses of the shown mushaf.
    @MainActor
    static func unitRange(
        of studio: VerseRepeatStudioConfig,
        numbering: PlaybackRangeNumbering
    ) -> (from: UInt16, to: UInt16)? {
        guard let from = numbering.verse(of: studio.startUnit),
              let to = numbering.verse(of: studio.endUnit)
        else { return nil }
        return (from.ayah, to.ayah)
    }

    /// The verses of the shown mushaf that hold a Hafs range. Some begin or end inside a Hafs verse, so
    /// those that start and end where the range does come first: Start takes in no neighbouring verse.
    @MainActor
    static func pickerRange(
        surah: UInt16,
        hafs: (from: UInt16, to: UInt16),
        recitedEntry: UInt16?,
        numbering: PlaybackRangeNumbering
    ) -> (from: UInt16, to: UInt16) {
        let low = numbering.firstVerse(holding: VerseKey(surah: surah, ayah: hafs.from)).ayah
        let high = max(low, numbering.lastVerse(holding: VerseKey(surah: surah, ayah: hafs.to)).ayah)
        let holding = low...high
        func span(_ ayah: UInt16) -> (from: UInt16, to: UInt16)? {
            let key = VerseKey(surah: surah, ayah: ayah)
            return numbering.hafsRange(from: key, to: key).map { (from: $0.start.ayah, to: $0.end.ayah) }
        }
        let first = holding.first { span($0)?.from == hafs.from } ?? low
        guard hafs.from == hafs.to else {
            let last = holding.last { $0 >= first && span($0)?.to == hafs.to } ?? high
            return (first, last)
        }
        // One Hafs verse can be two verses here: open on the one being recited.
        let exact = holding.filter { span($0)?.from == hafs.from && span($0)?.to == hafs.to }
        if let recited = recitedEntry, holding.contains(recited), exact.isEmpty || exact.contains(recited) {
            return (recited, recited)
        }
        let one = exact.first ?? first
        return (one, one)
    }

    /// `config` with the picked range: its Hafs verses, and the verses of the shown mushaf when it is not Hafs.
    @MainActor
    static func startConfig(
        _ config: VerseRepeatStudioConfig,
        from: UInt16,
        to: UInt16,
        numbering: PlaybackRangeNumbering
    ) -> VerseRepeatStudioConfig {
        var resolved = config
        let start = VerseKey(surah: config.surahNumber, ayah: from)
        let end = VerseKey(surah: config.surahNumber, ayah: to)
        if let range = numbering.hafsRange(from: start, to: end) {
            resolved.fromAyah = range.start.ayah
            resolved.toAyah = range.end.ayah
        }
        let units = numbering.targets(from: start, to: end)
        resolved.startUnit = units?.first
        resolved.endUnit = units?.last
        return resolved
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
        if player.readerOwnsPlayback {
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

    /// The reader's verses also play at 0.25x. The main player keeps the speed chosen here and starts at 0.5x.
    static func speedOptions(forReader: Bool, mainPresets: [Float]) -> [Float] {
        if forReader {
            return BayaanPlaybackConstants.versePlaybackSpeeds
        }
        return mainPresets.isEmpty ? BayaanPlaybackConstants.playbackSpeeds : mainPresets
    }

    private var speedOptions: [Float] {
        Self.speedOptions(forReader: player.readerOwnsPlayback, mainPresets: player.playbackSpeedPresets.options)
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    public var body: some View {
        let totalVerses = UInt16(max(1, numbering.verseCount(of: config.surahNumber)))
        let surahName = (try? engine.surah(number: config.surahNumber)).map {
            M5Formatting.surahDisplayName($0, language: language)
        } ?? BayaanPlayerStudyL10n.surahNumberLabel(config.surahNumber, engine: engine, language: language)
        let refText = referenceText(surahName: surahName)
        let isSingleVerse = fromAyah == toAyah
        let canRepeat = Self.canRepeat(surah: config.surahNumber, player: player, engine: engine)

        PlayerFlushActionSheet(
            title: tr("sheets:repeat.title", en: "Repeat Settings", ar: "إعدادات التكرار"),
            subtitle: refText,
            fixedHeightFraction: 0.82,
            usesScrollFallback: false
        ) {
            VStack(spacing: 0) {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: BayaanScale.ms(20)) {
                        // Single-Verse vs A-B Range Quick Mode
                        HStack(spacing: BayaanScale.ms(8)) {
                            chipButton(
                                title: language == .ar ? "آية واحدة" : "Single Verse",
                                active: isSingleVerse,
                                identifier: "repeat_mode_single"
                            ) {
                                toAyah = fromAyah
                            }
                            chipButton(
                                title: tr("sheets:repeat.verseRange", en: "Verse range", ar: "نطاق الآيات"),
                                active: !isSingleVerse,
                                identifier: "repeat_mode_range"
                            ) {
                                let widened = Self.widenedRange(
                                    from: fromAyah,
                                    to: toAyah,
                                    totalVerses: totalVerses
                                )
                                fromAyah = widened.from
                                toAyah = widened.to
                            }
                        }

                        // Verse Range Steppers
                        VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
                            sectionLabel(tr("sheets:repeat.verseRange", en: "Verse range", ar: "نطاق الآيات"))
                            rangeStepperRow(
                                label: tr("sheets:repeat.from", en: "From", ar: "من"),
                                value: fromAyah,
                                canDecrement: fromAyah > 1,
                                canIncrement: fromAyah < toAyah,
                                minusId: "repeat_from_minus",
                                plusId: "repeat_from_plus",
                                minusName: tr("native:repeat.startEarlier", en: "Start one verse earlier", ar: "ابدأ قبل ذلك بآية"),
                                plusName: tr("native:repeat.startLater", en: "Start one verse later", ar: "ابدأ بعد ذلك بآية"),
                                onDecrement: { fromAyah = max(1, fromAyah - 1) },
                                onIncrement: { fromAyah = min(toAyah, fromAyah + 1) }
                            )
                            rangeStepperRow(
                                label: tr("sheets:repeat.to", en: "To", ar: "إلى"),
                                value: toAyah,
                                canDecrement: toAyah > fromAyah,
                                canIncrement: toAyah < totalVerses,
                                minusId: "repeat_to_minus",
                                plusId: "repeat_to_plus",
                                minusName: tr("native:repeat.endEarlier", en: "End one verse earlier", ar: "أنهِ قبل ذلك بآية"),
                                plusName: tr("native:repeat.endLater", en: "End one verse later", ar: "أنهِ بعد ذلك بآية"),
                                onDecrement: { toAyah = max(fromAyah, toAyah - 1) },
                                onIncrement: { toAyah = min(totalVerses, toAyah + 1) }
                            )
                        }

                        // Playback Speed — horizontally scrollable so up to 8 speed chips never squeeze on narrow widths
                        VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
                            sectionLabel(tr("sheets:repeat.playSpeed", en: "Play speed", ar: "سرعة التشغيل"))
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: BayaanScale.ms(8)) {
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
                        VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
                            sectionLabel(tr("sheets:repeat.eachVerse", en: "Play each verse", ar: "تكرار كل آية"))
                            HStack(spacing: BayaanScale.ms(8)) {
                                ForEach(repeatValues, id: \.self) { value in
                                    chipButton(
                                        title: repeatLabel(value),
                                        active: config.verseRepeatCount == value,
                                        group: tr("sheets:repeat.eachVerse", en: "Play each verse", ar: "تكرار كل آية"),
                                        identifier: "repeat_verse_\(value)"
                                    ) {
                                        config.verseRepeatCount = value
                                    }
                                }
                            }
                        }

                        // Whole Range Repeat (`1 time`, `2 times`, `3 times`, `Loop`)
                        VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
                            sectionLabel(tr("sheets:repeat.range", en: "Play the range", ar: "تكرار النطاق"))
                            HStack(spacing: BayaanScale.ms(8)) {
                                ForEach(repeatValues, id: \.self) { value in
                                    chipButton(
                                        title: repeatLabel(value),
                                        active: config.rangeRepeatCount == value,
                                        group: tr("sheets:repeat.range", en: "Play the range", ar: "تكرار النطاق"),
                                        identifier: "repeat_range_\(value)"
                                    ) {
                                        config.rangeRepeatCount = value
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, BayaanScale.ms(20))
                    .padding(.vertical, BayaanScale.ms(18))
                }

                if !canRepeat {
                    timingsUnavailableNotice
                }

                // Sticky Footer CTA
                HStack(spacing: BayaanScale.ms(12)) {
                    if player.repeatStudio.isActive {
                        Button {
                            player.stopVerseRepeatStudio()
                            closeSheet()
                        } label: {
                            Text(tr("reader:toolbar.stop", en: "Stop", ar: "إيقاف"))
                                .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .bold, language: language))
                                .foregroundStyle(theme.error)
                                .frame(height: BayaanScale.ms(52))
                                .padding(.horizontal, BayaanScale.ms(20))
                                .background(theme.error.opacity(0.12), in: RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous))
                        }
                        .buttonStyle(BayaanPressScaleStyle())
                        .accessibilityIdentifier("repeat_studio_stop_button")
                    }

                    Button {
                        player.startVerseRepeatStudio(
                            Self.startConfig(config, from: fromAyah, to: toAyah, numbering: numbering)
                        )
                        closeSheet()
                    } label: {
                        HStack(spacing: BayaanScale.ms(8)) {
                            BayaanIconView(.play, size: BayaanScale.ms(18), color: theme.background)
                            Text(tr("sheets:repeat.start", en: "Start", ar: "ابدأ"))
                                .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .bold, language: language))
                                .foregroundStyle(theme.background)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: BayaanScale.ms(52))
                        .background(theme.text, in: RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous))
                    }
                    .buttonStyle(BayaanPressScaleStyle())
                    .disabled(!canRepeat)
                    .opacity(canRepeat ? 1.0 : 0.4)
                    .accessibilityIdentifier("repeat_studio_start_button")
                }
                .padding(.horizontal, BayaanScale.ms(20))
                .padding(.top, BayaanScale.ms(12))
                .padding(.bottom, BayaanScale.ms(14))
                .overlay(alignment: .top) {
                    Rectangle().fill(theme.text.opacity(0.10)).frame(height: 0.5)
                }
            }
        }
    }

    private func referenceText(surahName: String) -> String {
        let range = fromAyah == toAyah
            ? "\(config.surahNumber):\(fromAyah)"
            : "\(config.surahNumber):\(fromAyah)–\(toAyah)"
        let text = "\(surahName) \(ListeningFormatting.localizeDigits(range, language: language))"
        guard numbering.isHafsFallback else { return text }
        let hafs = BayaanPlayerStudyL10n.shortRewayah(.hafs, engine: engine, language: language)
        return "\(text) (\(hafs))"
    }

    private var timingsUnavailableNotice: some View {
        Text(MushafPlaybackErrorCode.verseTimingUnavailable.localizedMessage(engine: engine, language: language))
            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
            .foregroundStyle(theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, BayaanScale.ms(20))
            .padding(.bottom, BayaanScale.ms(12))
            .accessibilityIdentifier("repeat_studio_unavailable")
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
            .foregroundStyle(theme.textSecondary)
    }

    private func rangeStepperRow(
        label: String,
        value: UInt16,
        canDecrement: Bool,
        canIncrement: Bool,
        minusId: String,
        plusId: String,
        minusName: String,
        plusName: String,
        onDecrement: @escaping () -> Void,
        onIncrement: @escaping () -> Void
    ) -> some View {
        let number = ListeningFormatting.localizeDigits("\(value)", language: language)
        return HStack {
            Text(label)
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                .foregroundStyle(theme.text)
                // Said with the number.
                .accessibilityHidden(true)
            Spacer()
            HStack(spacing: BayaanScale.ms(12)) {
                stepperCircle(symbol: "−", name: minusName, value: number, disabled: !canDecrement, identifier: minusId, action: onDecrement)
                Text(number)
                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .monospacedDigit()
                    .frame(minWidth: BayaanScale.ms(28))
                    .accessibilityLabel("\(label) \(number)")
                stepperCircle(symbol: "+", name: plusName, value: number, disabled: !canIncrement, identifier: plusId, action: onIncrement)
            }
        }
    }

    private func stepperCircle(
        symbol: String,
        name: String,
        value: String,
        disabled: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(symbol)
                .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .bold, language: language))
                .foregroundStyle(disabled ? theme.text.opacity(0.20) : theme.text)
                .frame(width: BayaanScale.ms(32), height: BayaanScale.ms(32))
                .background(theme.text.opacity(0.06), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1.0)
        .accessibilityLabel(name)
        // VoiceOver says the new number after each tap.
        .accessibilityValue(value)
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
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                .foregroundStyle(active ? theme.background : theme.text)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, BayaanScale.ms(14))
                .padding(.vertical, BayaanScale.ms(8))
                .frame(minWidth: BayaanScale.ms(52))
                .background(
                    active ? theme.text : theme.text.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous)
                )
        }
        .buttonStyle(BayaanPressScaleStyle())
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    /// `group` tells the two rows of the same choices apart for VoiceOver.
    private func chipButton(
        title: String,
        active: Bool,
        group: String? = nil,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                .foregroundStyle(active ? theme.background : theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.70)
                .padding(.horizontal, BayaanScale.ms(4))
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.ms(8))
                .background(
                    active ? theme.text : theme.text.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous)
                )
        }
        .buttonStyle(BayaanPressScaleStyle())
        .accessibilityLabel(group.map { $0 + (language == .ar ? "، " : ", ") + title } ?? title)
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
