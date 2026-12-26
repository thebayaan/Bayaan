import BayaanCoreModels
import SwiftUI

// MARK: - Shared Player / Study Localization Helpers

/// Centralized Rust-first i18n helper for Player, Study, VerseActions, OptionsMenu, Ambient,
/// MiniPlayer, and CarPlay surfaces. Resolves verified keys from `bayaan_data/locales/{en,ar}/*.json`
/// via `engine.translateLocalized(...)` / `translateWithLocalized(...)` / `translatePlural(...)`,
/// falling back to exact verified `locales/ar/*.json` strings when `engine` is nil, stubbed,
/// or overridden by SwiftUI `.environment(\.bayaanLanguage, ...)`.
internal enum BayaanPlayerStudyL10n {
    static func appName(language: LanguageCode) -> String {
        language == .ar ? "بيان" : "Bayaan"
    }

    static func t(
        _ key: String,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode,
        en: String,
        ar: String
    ) -> String {
        let fallback = language == .ar ? ar : en
        if let engine, engine.currentLanguage() == language {
            let value = engine.translateLocalized(key, localizeDigits: true)
            if !value.isEmpty && value != key {
                return value
            }
        }
        return fallback
    }

    static func tWith(
        _ key: String,
        params: [TranslationParam],
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode,
        en: String,
        ar: String
    ) -> String {
        if let engine, engine.currentLanguage() == language {
            let value = engine.translateWithLocalized(
                key: key,
                params: params,
                localizeDigits: true
            )
            if !value.isEmpty && value != key && !value.contains("{{") {
                return value
            }
        }
        var rendered = language == .ar ? ar : en
        for param in params {
            rendered = rendered.replacingOccurrences(of: "{{\(param.key)}}", with: param.value)
        }
        return language == .ar
            ? ListeningFormatting.localizeDigits(rendered, language: language)
            : rendered
    }

    static func tPlural(
        _ key: String,
        count: Int,
        params: [TranslationParam] = [],
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode,
        enOne: String,
        enOther: String,
        arZero: String? = nil,
        arOne: String,
        arTwo: String,
        arFew: String,
        arMany: String? = nil,
        arOther: String
    ) -> String {
        if let engine, engine.currentLanguage() == language {
            let value = engine.translatePlural(key: key, count: Int64(count), params: params)
            if !value.isEmpty && value != key && !value.contains("{{") {
                return language == .ar
                    ? engine.localizeDigits(language: language, text: value)
                    : value
            }
        }
        let template: String
        if language == .ar {
            let absN = abs(count)
            let mod100 = absN % 100
            if absN == 0 {
                template = arZero ?? arOther
            } else if absN == 1 {
                template = arOne
            } else if absN == 2 {
                template = arTwo
            } else if (3...10).contains(mod100) {
                template = arFew
            } else if (11...99).contains(mod100) {
                template = arMany ?? arOther
            } else {
                template = arOther
            }
        } else {
            template = count == 1 ? enOne : enOther
        }
        let countText = ListeningFormatting.localizeDigits("\(count)", language: language)
        var rendered = template.replacingOccurrences(of: "{{count}}", with: countText)
        for param in params {
            rendered = rendered.replacingOccurrences(of: "{{\(param.key)}}", with: param.value)
        }
        return language == .ar
            ? ListeningFormatting.localizeDigits(rendered, language: language)
            : rendered
    }

    static func percent(
        _ value: Int,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        let digits = ListeningFormatting.localizeDigits("\(value)", language: language)
        return tWith(
            "sheets:percent",
            params: [TranslationParam(key: "value", value: digits)],
            engine: engine,
            language: language,
            en: "{{value}}%",
            ar: "{{value}}٪"
        )
    }

    static func surahNumberLabel(
        _ number: UInt16,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        let num = ListeningFormatting.localizeDigits("\(number)", language: language)
        return tWith(
            "common:labels.surahNumber",
            params: [TranslationParam(key: "number", value: num)],
            engine: engine,
            language: language,
            en: "Surah {{number}}",
            ar: "سورة {{number}}"
        )
    }

    static func shortRewayah(
        _ rewayah: RewayahId,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        let (key, en, ar): (String, String, String) = switch rewayah {
        case .hafs: ("content:rewayah.short.hafs", "Hafs", "حفص")
        case .shubah: ("content:rewayah.short.shubah", "Shu'bah", "شعبة")
        case .bazzi: ("content:rewayah.short.al-bazzi", "Al-Bazzi", "البزي")
        case .qunbul: ("content:rewayah.short.qunbul", "Qunbul", "قنبل")
        case .warsh: ("content:rewayah.short.warsh", "Warsh", "ورش")
        case .qalun: ("content:rewayah.short.qalun", "Qalun", "قالون")
        case .duri: ("content:rewayah.short.al-duri-abi-amr", "Al-Duri (Abu Amr)", "الدوري (أبو عمرو)")
        case .susi: ("content:rewayah.short.al-susi", "Al-Susi", "السوسي")
        }
        return t(key, engine: engine, language: language, en: en, ar: ar)
    }

    static func recitationStyle(
        _ style: RecitationStyleKind,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        if let engine {
            return M5Formatting.localizedRecitationStyle(style, engine: engine, language: language)
        }
        return M5Formatting.localizedRecitationStyle(style, optionalEngine: nil, language: language)
    }

    static func localizedStreamName(
        _ stream: CatalogRewayatStream,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        let fallback = stream.displayName.isEmpty ? stream.rawName : stream.displayName
        if let engine {
            return M5Formatting.localizedRewayahName(
                slug: stream.slug,
                fallback: fallback,
                engine: engine,
                language: language
            )
        }
        return M5Formatting.localizedRewayahName(
            slug: stream.slug,
            fallback: fallback,
            optionalEngine: nil,
            language: language
        )
    }

    /// Tracks store their names in the language they were queued in, so both languages resolve them by id.
    static func localizedTrackTitle(
        _ track: AudioTrack,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        guard !track.id.hasPrefix("upload-"), let surahNum = track.surah else {
            return track.title
        }
        if let surah = try? engine?.surah(number: surahNum) {
            let name = M5Formatting.surahDisplayName(surah, language: language)
            if !name.isEmpty {
                if track.source == .mushaf, let ayah = track.ayah {
                    let sNum = ListeningFormatting.localizeDigits("\(surahNum)", language: language)
                    let aNum = ListeningFormatting.localizeDigits("\(ayah)", language: language)
                    return tWith(
                        "reader:verseLabel",
                        params: [
                            TranslationParam(key: "surah", value: name),
                            TranslationParam(key: "surahNumber", value: sNum),
                            TranslationParam(key: "ayah", value: aNum),
                        ],
                        engine: engine,
                        language: language,
                        en: "\(name) \(sNum):\(aNum)",
                        ar: "\(name) \(sNum):\(aNum)"
                    )
                }
                return name
            }
        }
        return track.title
    }

    static func localizedTrackArtist(
        _ track: AudioTrack,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        if let reciterId = track.reciterId, !reciterId.isEmpty {
            if let name = try? engine?.reciterDisplayName(reciterId: reciterId, arabic: language == .ar),
               !name.isEmpty {
                return name
            }
            if language == .ar,
               let rec = try? engine?.reciter(id: reciterId),
               let arName = rec.nameArabic,
               !arName.isEmpty {
                return arName
            }
        }
        return track.artist.isEmpty ? appName(language: language) : track.artist
    }

    /// Title of a queue row, with the surah's number (`QueueList.tsx` `useRowDisplay`).
    static func queueRowTitle(
        _ track: AudioTrack,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        let title = localizedTrackTitle(track, engine: engine, language: language)
        guard track.source == .main, let surah = track.surah, surah > 0 else { return title }
        return "\(ListeningFormatting.localizeDigits("\(surah)", language: language)). \(title)"
    }

    /// Second line of a queue row: the reciter, then what tells the recitation apart from others of the surah
    /// (`QueuePane.tsx`). A Quran track's stored subtitle is not used: it keeps the language it was queued in,
    /// and can hold the reciter's or the surah's name.
    static func queueRowSubtitle(
        _ track: AudioTrack,
        upload: UserUploadRecord? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        let row = queueRowNames(track, upload: upload, engine: engine, language: language)
        return ([row.artist] + row.tags).joined(separator: " · ")
    }

    /// The reciter of a queue row and its tags, such as the rewayah (`useRowDisplay` in `QueueList.tsx`).
    static func queueRowNames(
        _ track: AudioTrack,
        upload: UserUploadRecord? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> (artist: String, tags: [String]) {
        let artist = localizedTrackArtist(track, engine: engine, language: language)
        let tags: [String]
        if track.source != .main {
            let isRepeated = track.subtitle == track.artist || track.subtitle == artist
            tags = track.subtitle.isEmpty || isRepeated ? [] : [track.subtitle]
        } else if track.id.hasPrefix("upload-") {
            tags = upload.map { uploadTags($0, engine: engine, language: language) } ?? []
        } else if let reciterId = track.reciterId,
                  let reciter = try? engine?.reciter(id: reciterId),
                  let stream = reciter.rewayat.first(where: { $0.id == track.rewayahId }) {
            tags = [localizedStreamName(stream, engine: engine, language: language)]
        } else {
            tags = []
        }
        return (artist, tags)
    }

    /// Verse range, recording type and category of an upload.
    private static func uploadTags(
        _ upload: UserUploadRecord,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> [String] {
        var tags: [String] = []
        if let start = upload.startVerse, start > 0 {
            if let end = upload.endVerse, end > 0 {
                tags.append(ListeningFormatting.localizeDigits("\(start)-\(end)", language: language))
            } else {
                let verse = ListeningFormatting.localizeDigits("\(start)", language: language)
                tags.append(tWith(
                    "player:queue.verseShort",
                    params: [TranslationParam(key: "verse", value: verse)],
                    engine: engine,
                    language: language,
                    en: "v{{verse}}",
                    ar: "آية {{verse}}"
                ))
            }
        }
        switch upload.recordingType {
        case .salah:
            tags.append(t("player:uploads.recordingType.salah", engine: engine, language: language, en: "Salah", ar: "صلاة"))
        case .studio:
            tags.append(t("player:uploads.recordingType.studio", engine: engine, language: language, en: "Studio", ar: "استوديو"))
        case nil:
            break
        }
        if upload.uploadType == .other, let category = upload.category, let engine {
            tags.append(BayaanUploadMetadataOptions.localizedCategory(category, engine: engine, language: language))
        }
        return tags
    }

    static func highlightColorName(
        forKey key: String,
        fallback: String,
        language: LanguageCode
    ) -> String {
        guard language == .ar else { return fallback }
        switch key.lowercased() {
        case "yellow": return "أصفر"
        case "green": return "أخضر"
        case "blue": return "أزرق"
        case "orange": return "برتقالي"
        case "purple": return "بنفسجي"
        default: return fallback
        }
    }

    static func sectionTitle(_ text: String, language: LanguageCode) -> String {
        language.isRTL ? text : text.uppercased()
    }
}

// MARK: - Localized Digit & Listening Time Formatting

/// Shared localization helpers for player speed, sleep timer countdowns, seek intervals,
/// and tabular timestamps (`ListeningMenus.tsx`, `Controls.tsx`, `ProgressBar.tsx`).
public enum ListeningFormatting {
    /// Localizes ASCII digits (`0-9`) to Eastern Arabic-Indic numerals (`٠-٩`) and `.` to `٫`
    /// when `language == .ar`, matching `localizeDigits()` in `origin/develop`.
    public static func localizeDigits(_ raw: String, language: LanguageCode) -> String {
        guard language == .ar else { return raw }
        return String(
            raw.replacingOccurrences(of: ".", with: "٫").map { ch -> Character in
                if let d = ch.wholeNumberValue, (0...9).contains(d),
                   let scalar = UnicodeScalar(0x0660 + d) {
                    return Character(scalar)
                }
                return ch
            }
        )
    }

    /// Formats playback speed with exact localized digits and decimal separator (`1.25x` / `١٫٢٥x`).
    public static func formattedSpeed(_ rate: Float, language: LanguageCode) -> String {
        "\(formattedSpeedNumber(rate, language: language))x"
    }

    /// Speed as listed in menus and sheets, where the sign is translated (`1.25x` / `١٫٢٥×`).
    static func formattedSpeedOption(
        _ rate: Float,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        BayaanPlayerStudyL10n.tWith(
            "sheets:playbackSpeed.speed",
            params: [TranslationParam(key: "speed", value: formattedSpeedNumber(rate, language: language))],
            engine: engine,
            language: language,
            en: "{{speed}}x",
            ar: "{{speed}}×"
        )
    }

    private static func formattedSpeedNumber(_ rate: Float, language: LanguageCode) -> String {
        let rounded = (Double(rate) * 100.0).rounded() / 100.0
        var raw = String(format: "%.2f", rounded)
        while raw.contains(".") && (raw.hasSuffix("0") || raw.hasSuffix(".")) {
            raw.removeLast()
        }
        return localizeDigits(raw, language: language)
    }

    /// Formats duration in milliseconds as `M:SS` or `H:MM:SS` with localized numerals.
    public static func formatDuration(ms: UInt64, language: LanguageCode = .en) -> String {
        let totalSeconds = Int(ms / 1000)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        let raw = hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
        return localizeDigits(raw, language: language)
    }

    /// Formats active sleep-timer remaining countdown matching `ListeningMenus.tsx:89-93`
    /// and `audio_contract_reference.json:435`:
    /// - `< 60s`: seconds remaining
    /// - `>= 60s`: `ceil(sec / 60)` minutes remaining
    /// - `.endOfSurah`: `"End of Surah"`
    public static func sleepTimerMenuTitle(
        mode: SleepTimerMode,
        remainingSeconds: Int?,
        language: LanguageCode = .en,
        engine: (any BayaanEngineProtocol)? = nil
    ) -> String {
        switch mode {
        case .off:
            return BayaanPlayerStudyL10n.t(
                "sheets:sleepTimer.title",
                engine: engine,
                language: language,
                en: "Sleep Timer",
                ar: "مؤقت النوم"
            )
        case .endOfSurah:
            return language == .ar ? "نهاية السورة" : "End of Surah"
        case .countdown:
            let sec = max(0, remainingSeconds ?? 0)
            guard sec > 0 else {
                return BayaanPlayerStudyL10n.t(
                    "sheets:sleepTimer.title",
                    engine: engine,
                    language: language,
                    en: "Sleep Timer",
                    ar: "مؤقت النوم"
                )
            }
            if sec < 60 {
                return BayaanPlayerStudyL10n.tPlural(
                    "sheets:sleepTimer.secondsRemaining",
                    count: sec,
                    engine: engine,
                    language: language,
                    enOne: "{{count}} second remaining",
                    enOther: "{{count}} seconds remaining",
                    arZero: "لم يتبقَّ شيء",
                    arOne: "تبقّت ثانية واحدة",
                    arTwo: "تبقّت ثانيتان",
                    arFew: "تبقّت {{count}} ثوانٍ",
                    arMany: "تبقّت {{count}} ثانيةً",
                    arOther: "تبقّت {{count}} ثانية"
                )
            }
            let mins = max(1, Int(ceil(Double(sec) / 60.0)))
            return BayaanPlayerStudyL10n.tPlural(
                "sheets:sleepTimer.minutesRemaining",
                count: mins,
                engine: engine,
                language: language,
                enOne: "{{count}} minute remaining",
                enOther: "{{count}} minutes remaining",
                arZero: "لم يتبقَّ شيء",
                arOne: "تبقّت دقيقة واحدة",
                arTwo: "تبقّت دقيقتان",
                arFew: "تبقّت {{count}} دقائق",
                arMany: "تبقّت {{count}} دقيقةً",
                arOther: "تبقّت {{count}} دقيقة"
            )
        }
    }

    /// Formats active sleep-timer remaining countdown from minute-bucketed / sub-minute values
    /// (decoupled from 1 Hz `sleepTimerRemainingSeconds` so `SleepTimerMenu` never rebuilds every second).
    public static func sleepTimerMenuTitle(
        mode: SleepTimerMode,
        displayMinutes: Int?,
        subMinuteSeconds: Int?,
        language: LanguageCode = .en,
        engine: (any BayaanEngineProtocol)? = nil
    ) -> String {
        switch mode {
        case .off:
            return BayaanPlayerStudyL10n.t(
                "sheets:sleepTimer.title",
                engine: engine,
                language: language,
                en: "Sleep Timer",
                ar: "مؤقت النوم"
            )
        case .endOfSurah:
            return language == .ar ? "نهاية السورة" : "End of Surah"
        case .countdown:
            if let sec = subMinuteSeconds, sec > 0 {
                return BayaanPlayerStudyL10n.tPlural(
                    "sheets:sleepTimer.secondsRemaining",
                    count: sec,
                    engine: engine,
                    language: language,
                    enOne: "{{count}} second remaining",
                    enOther: "{{count}} seconds remaining",
                    arZero: "لم يتبقَّ شيء",
                    arOne: "تبقّت ثانية واحدة",
                    arTwo: "تبقّت ثانيتان",
                    arFew: "تبقّت {{count}} ثوانٍ",
                    arMany: "تبقّت {{count}} ثانيةً",
                    arOther: "تبقّت {{count}} ثانية"
                )
            }
            if let mins = displayMinutes, mins > 0 {
                return BayaanPlayerStudyL10n.tPlural(
                    "sheets:sleepTimer.minutesRemaining",
                    count: mins,
                    engine: engine,
                    language: language,
                    enOne: "{{count}} minute remaining",
                    enOther: "{{count}} minutes remaining",
                    arZero: "لم يتبقَّ شيء",
                    arOne: "تبقّت دقيقة واحدة",
                    arTwo: "تبقّت دقيقتان",
                    arFew: "تبقّت {{count}} دقائق",
                    arMany: "تبقّت {{count}} دقيقةً",
                    arOther: "تبقّت {{count}} دقيقة"
                )
            }
            return BayaanPlayerStudyL10n.t(
                "sheets:sleepTimer.title",
                engine: engine,
                language: language,
                en: "Sleep Timer",
                ar: "مؤقت النوم"
            )
        }
    }

    public static func sleepTimerMinuteOptionLabel(
        _ minutes: Int,
        language: LanguageCode,
        engine: (any BayaanEngineProtocol)? = nil
    ) -> String {
        BayaanPlayerStudyL10n.tPlural(
            "sheets:sleepTimer.minutesOption",
            count: minutes,
            engine: engine,
            language: language,
            enOne: "{{count}} min",
            enOther: "{{count}} min",
            arZero: "{{count}} دقيقة",
            arOne: "دقيقة واحدة",
            arTwo: "دقيقتان",
            arFew: "{{count}} دقائق",
            arMany: "{{count}} دقيقة",
            arOther: "{{count}} دقيقة"
        )
    }

    /// Returns whether a minute preset should show a checkmark (`±toleranceMinutes`, default `2` min,
    /// matching `selectedTimerOption` in `constants/playback.ts` and Rust `audioSelectedSleepTimerOption()`).
    @MainActor
    public static func isSleepTimerPresetSelected(
        minutes: Int,
        player: BayaanAudioPlayer
    ) -> Bool {
        if let rustSelected = player.selectedSleepTimerOption,
           let parsed = Int(rustSelected) {
            return parsed == minutes
        }
        guard case .countdown = player.sleepTimerMode else { return false }
        let tolerance = Int(player.sleepTimerPresets.toleranceMinutes)
        if let displayMins = player.sleepTimerDisplayMinutes, displayMins > 0 {
            return abs(displayMins - minutes) <= tolerance
        }
        if let subSec = player.sleepTimerSubMinuteSeconds, subSec > 0 {
            return abs(1 - minutes) <= tolerance
        }
        return false
    }
}

// MARK: - Native `PlaybackSpeedMenu` (`ListeningMenus.tsx:24-61` 1:1)

/// Native SwiftUI `Menu` anchored to the player's speed button on BOTH iPhone and iPad
/// (`ipad-standards` goal 6: identical native pick-one checkmark menu across devices).
///
/// Sourced directly from Rust `player.playbackSpeedPresets.options` (`[0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]`).
public struct PlaybackSpeedMenu<TriggerLabel: View>: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let player: BayaanAudioPlayer
    public let engine: any BayaanEngineProtocol
    public let useNativeMenu: Bool
    public let accessibilityIdentifierText: String
    public let onOpenSheet: (() -> Void)?
    public let label: () -> TriggerLabel

    public init(
        player: BayaanAudioPlayer,
        engine: any BayaanEngineProtocol,
        useNativeMenu: Bool = true,
        accessibilityIdentifier: String = "player_speed_menu",
        onOpenSheet: (() -> Void)? = nil,
        @ViewBuilder label: @escaping () -> TriggerLabel
    ) {
        self.player = player
        self.engine = engine
        self.useNativeMenu = useNativeMenu
        self.accessibilityIdentifierText = accessibilityIdentifier
        self.onOpenSheet = onOpenSheet
        self.label = label
    }

    private var speedOptions: [Float] {
        let presets = player.playbackSpeedPresets.options
        return presets.isEmpty ? BayaanPlaybackConstants.playbackSpeeds : presets
    }

    private var formattedCurrentRate: String {
        ListeningFormatting.formattedSpeed(player.currentPlaybackRate, language: language)
    }

    private var speedSectionTitle: String {
        BayaanPlayerStudyL10n.t(
            "sheets:playbackSpeed.title",
            engine: engine,
            language: language,
            en: "Playback Speed",
            ar: "سرعة التشغيل"
        )
    }

    private var speedAccessibilityLabel: String {
        let sep = language == .ar ? "، " : ", "
        return "\(speedSectionTitle)\(sep)\(formattedCurrentRate)"
    }

    public var body: some View {
        if useNativeMenu {
            Menu {
                Section(speedSectionTitle) {
                    ForEach(speedOptions, id: \.self) { speed in
                        let isSelected = abs(player.currentPlaybackRate - speed) < 0.01
                        let title = ListeningFormatting.formattedSpeedOption(speed, engine: engine, language: language)
                        Toggle(
                            title,
                            isOn: Binding(
                                get: { isSelected },
                                set: { _ in player.setPlaybackRate(speed) }
                            )
                        )
                        .tint(theme.text)
                        .accessibilityIdentifier("speed_menu_option_\(Self.speedId(speed))")
                    }
                }
            } label: {
                label()
            }
            .tint(theme.text)
            .accessibilityLabel(speedAccessibilityLabel)
            .accessibilityIdentifier(accessibilityIdentifierText)
        } else {
            Button {
                onOpenSheet?()
            } label: {
                label()
            }
            .buttonStyle(BayaanPressScaleStyle())
            .accessibilityLabel(speedAccessibilityLabel)
            .accessibilityIdentifier(accessibilityIdentifierText)
        }
    }

    private static func speedId(_ speed: Float) -> String {
        let rounded = (Double(speed) * 100.0).rounded() / 100.0
        var raw = String(format: "%.2f", rounded)
        while raw.contains(".") && (raw.hasSuffix("0") || raw.hasSuffix(".")) {
            raw.removeLast()
        }
        return raw
    }
}

// MARK: - Native `SleepTimerMenu` (`ListeningMenus.tsx:63-124` 1:1)

/// Native SwiftUI `Menu` anchored to the player's sleep timer button on BOTH iPhone and iPad.
///
/// Displays live remaining countdown as the menu section header when active, grouped minute presets
/// (`5, 15, 30, 45, 60` min) + `End of Surah` with active checkmark, and a destructive
/// `"Turn Off Timer"` action when active.
public struct SleepTimerMenu<TriggerLabel: View>: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let player: BayaanAudioPlayer
    public let useNativeMenu: Bool
    public let accessibilityIdentifierText: String
    public let onOpenSheet: (() -> Void)?
    public let label: () -> TriggerLabel

    public init(
        player: BayaanAudioPlayer,
        useNativeMenu: Bool = true,
        accessibilityIdentifier: String = "player_sleep_timer_menu",
        onOpenSheet: (() -> Void)? = nil,
        @ViewBuilder label: @escaping () -> TriggerLabel
    ) {
        self.player = player
        self.useNativeMenu = useNativeMenu
        self.accessibilityIdentifierText = accessibilityIdentifier
        self.onOpenSheet = onOpenSheet
        self.label = label
    }

    private var presets: SleepTimerPresetsModel {
        player.sleepTimerPresets
    }

    private var minuteOptions: [Int] {
        let rustMinutes = presets.presetMinutes.map(Int.init)
        return rustMinutes.isEmpty ? BayaanPlaybackConstants.sleepTimerOptionsMinutes : rustMinutes
    }

    private var menuTitle: String {
        ListeningFormatting.sleepTimerMenuTitle(
            mode: player.sleepTimerMode,
            displayMinutes: player.sleepTimerDisplayMinutes,
            subMinuteSeconds: player.sleepTimerSubMinuteSeconds,
            language: language,
            engine: player.ambientMixer.localizationEngine
        )
    }

    private var sleepTimerBaseTitle: String {
        BayaanPlayerStudyL10n.t(
            "sheets:sleepTimer.title",
            engine: player.ambientMixer.localizationEngine,
            language: language,
            en: "Sleep Timer",
            ar: "مؤقت النوم"
        )
    }

    private var turnOffTimerTitle: String {
        BayaanPlayerStudyL10n.t(
            "sheets:sleepTimer.turnOff",
            engine: player.ambientMixer.localizationEngine,
            language: language,
            en: "Turn Off Timer",
            ar: "إيقاف المؤقت"
        )
    }

    private var selectedPresetMinutes: Int? {
        minuteOptions.first {
            ListeningFormatting.isSleepTimerPresetSelected(minutes: $0, player: player)
        }
    }

    public var body: some View {
        let currentTitle = menuTitle
        let active = player.isSleepTimerActive
        let selectedMinutes = selectedPresetMinutes
        let options = minuteOptions
        let engineRef = player.ambientMixer.localizationEngine
        let optionLabels = options.map {
            ListeningFormatting.sleepTimerMinuteOptionLabel($0, language: language, engine: engineRef)
        }
        let sep = language == .ar ? "، " : ", "
        let accessibilityTitle = active ? "\(sleepTimerBaseTitle)\(sep)\(currentTitle)" : sleepTimerBaseTitle

        let themeSignature = "\(theme.readingThemeID.rawValue)|\(theme.primaryAccent.rawValue)|\(theme.isDarkMode)"

        if useNativeMenu {
            SleepTimerNativeMenuView(
                menuTitle: currentTitle,
                minuteOptions: options,
                minuteOptionLabels: optionLabels,
                turnOffLabel: turnOffTimerTitle,
                accessibilityTitle: accessibilityTitle,
                selectedMinutes: selectedMinutes,
                isActive: active,
                tintColor: theme.text,
                language: language,
                themeSignature: themeSignature,
                accessibilityIdentifierText: accessibilityIdentifierText,
                onSelectMinutes: { minutes in
                    player.setSleepTimer(minutes: minutes)
                },
                onCancel: {
                    player.cancelSleepTimer()
                },
                label: label
            )
            .equatable()
        } else {
            Button {
                onOpenSheet?()
            } label: {
                label()
            }
            .buttonStyle(BayaanPressScaleStyle())
            .accessibilityLabel(accessibilityTitle)
            .accessibilityIdentifier(accessibilityIdentifierText)
        }
    }
}

/// Equatable inner `Menu` view isolated from `player.sleepTimerRemainingSeconds` ticks:
/// SwiftUI skips re-rendering the live `UIMenu` unless the rendered title, selection, or theme actually changes,
/// preventing 1Hz UIKit menu rebuilds from dropping taps while a countdown is active.
private struct SleepTimerNativeMenuView<TriggerLabel: View>: View, @preconcurrency Equatable {
    let menuTitle: String
    let minuteOptions: [Int]
    let minuteOptionLabels: [String]
    let turnOffLabel: String
    let accessibilityTitle: String
    let selectedMinutes: Int?
    let isActive: Bool
    let tintColor: Color
    let language: LanguageCode
    let themeSignature: String
    let accessibilityIdentifierText: String
    let onSelectMinutes: (Int) -> Void
    let onCancel: () -> Void
    let label: () -> TriggerLabel

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.menuTitle == rhs.menuTitle &&
        lhs.minuteOptions == rhs.minuteOptions &&
        lhs.minuteOptionLabels == rhs.minuteOptionLabels &&
        lhs.turnOffLabel == rhs.turnOffLabel &&
        lhs.accessibilityTitle == rhs.accessibilityTitle &&
        lhs.selectedMinutes == rhs.selectedMinutes &&
        lhs.isActive == rhs.isActive &&
        lhs.language == rhs.language &&
        lhs.themeSignature == rhs.themeSignature &&
        lhs.accessibilityIdentifierText == rhs.accessibilityIdentifierText
    }

    var body: some View {
        Menu {
            Section(menuTitle) {
                ForEach(Array(minuteOptions.enumerated()), id: \.element) { idx, minutes in
                    let isSelected = selectedMinutes == minutes
                    let optionTitle = idx < minuteOptionLabels.count
                        ? minuteOptionLabels[idx]
                        : ListeningFormatting.sleepTimerMinuteOptionLabel(minutes, language: language)
                    Toggle(
                        optionTitle,
                        isOn: Binding(
                            get: { isSelected },
                            set: { _ in onSelectMinutes(minutes) }
                        )
                    )
                    .tint(tintColor)
                    .accessibilityIdentifier("sleep_menu_option_\(minutes)")
                }
            }

            if isActive {
                Section {
                    Button(role: .destructive) {
                        onCancel()
                    } label: {
                        Label(turnOffLabel, systemImage: "timer")
                    }
                    .accessibilityIdentifier("sleep_menu_turn_off")
                }
            }
        } label: {
            label()
        }
        .tint(tintColor)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityIdentifier(accessibilityIdentifierText)
    }
}
