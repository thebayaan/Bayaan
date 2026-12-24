import BayaanCoreModels
import Foundation
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Playback Notice Evaluator (`origin/develop` `app/mushaf.tsx` + `mushaf_contract_reference.json:910-939`)

public enum MushafPlaybackErrorCode: String, CaseIterable, Sendable {
    case timestampsUnavailable = "TIMESTAMPS_UNAVAILABLE_ERROR"
    case timestampsLoadFailed = "TIMESTAMPS_LOAD_FAILED_ERROR"
    case audioLoadFailed = "AUDIO_LOAD_FAILED_ERROR"
    case verseTimingUnavailable = "VERSE_TIMING_UNAVAILABLE_ERROR"
    case rangeUnplayable = "RANGE_UNPLAYABLE_ERROR"

    public var message: String {
        switch self {
        case .timestampsUnavailable:
            return "Timestamps unavailable for this reciter on this surah. Try a different reciter."
        case .timestampsLoadFailed:
            return "Couldn't load the verse timings. Check your internet connection and try again."
        case .audioLoadFailed:
            return "Couldn't play the audio for this surah. Check your internet connection and try again."
        case .verseTimingUnavailable:
            return "Verse-by-verse playback isn't available for this reciter on this surah. Try a different reciter."
        case .rangeUnplayable:
            return "This selection has no verses to play for this reciter. Try a different reciter or range."
        }
    }

    public func localizedMessage(
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        switch self {
        case .timestampsUnavailable:
            return RecitationL10n.tr(
                "reader:playback.timestampsUnavailable",
                engine: engine,
                language: language,
                en: message,
                ar: "توقيت الآيات غير متاح لهذا القارئ في هذه السورة. جرّب قارئًا آخر."
            )
        case .timestampsLoadFailed:
            return RecitationL10n.tr(
                "reader:playback.timestampsLoadFailed",
                engine: engine,
                language: language,
                en: message,
                ar: "تعذّر تحميل توقيت الآيات. يُرجى التحقق من اتصالك بالإنترنت والمحاولة مرة أخرى."
            )
        case .audioLoadFailed:
            return RecitationL10n.tr(
                "reader:playback.audioLoadFailed",
                engine: engine,
                language: language,
                en: message,
                ar: "تعذّر تشغيل تلاوة هذه السورة. يُرجى التحقق من اتصالك بالإنترنت والمحاولة مرة أخرى."
            )
        case .verseTimingUnavailable:
            return RecitationL10n.tr(
                "reader:playback.verseTimingUnavailable",
                engine: engine,
                language: language,
                en: message,
                ar: "التشغيل آيةً بآية غير متاح لهذا القارئ في هذه السورة. جرّب قارئًا آخر."
            )
        case .rangeUnplayable:
            return RecitationL10n.tr(
                "reader:playback.rangeUnplayable",
                engine: engine,
                language: language,
                en: message,
                ar: "لا توجد آيات قابلة للتشغيل في هذا النطاق لهذا القارئ. جرّب قارئًا أو نطاقًا آخر."
            )
        }
    }

    /// The refusal the player bar shows in place of its idle buttons (`MushafPlayerBar.tsx`). On iOS 26 RN has a
    /// native toolbar without room for it, and an error that playing again may clear is only a notice.
    static func shownInBar(_ error: String?, liquidGlass: Bool) -> MushafPlaybackErrorCode? {
        guard !liquidGlass,
              let code = error.flatMap({ MushafPlaybackErrorCode(rawValue: $0) }),
              !code.isRetryable
        else { return nil }
        return code
    }

    public var isRetryable: Bool {
        switch self {
        case .timestampsLoadFailed, .audioLoadFailed:
            return true
        case .timestampsUnavailable, .verseTimingUnavailable, .rangeUnplayable:
            return false
        }
    }
}

public struct MushafPlaybackNotice: Equatable, Sendable {
    public let title: String
    public let message: String?
    public let preset: MushafToastPreset

    public init(title: String, message: String? = nil, preset: MushafToastPreset = .info) {
        self.title = title
        self.message = message
        self.preset = preset
    }
}

/// Pure evaluator mirroring `getPlaybackNotice()` and `formatPlaybackInfo()` from
/// `origin/develop/app/mushaf.tsx` & `mushaf_contract_reference.json:881-939`.
public enum MushafPlaybackNoticeEvaluator {
    /// The numbering mode worth a notice. Below iOS 26 the player bar names an untracked surah itself, so
    /// only a skipped start verse needs one (`getPlayerBarNotice`, `store/mushafPlayerStore.ts`).
    static func noticedNumberingMode(
        _ mode: MushafPlaybackNumberingMode,
        ignoredStartVerseKey: String?,
        liquidGlass: Bool
    ) -> MushafPlaybackNumberingMode {
        liquidGlass || ignoredStartVerseKey != nil ? mode : .tracked
    }

    public static func evaluate(
        numberingMode: MushafPlaybackNumberingMode,
        timestampError: String?,
        ignoredStartVerseKey: String?,
        surahName: String? = nil,
        rewayahLabel: String = "Hafs",
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode? = nil
    ) -> MushafPlaybackNotice? {
        _ = rewayahLabel
        let resolvedLang = language ?? engine?.currentLanguage() ?? .en
        if let err = timestampError, !err.isEmpty {
            let resolvedMessage = MushafPlaybackErrorCode(rawValue: err)?
                .localizedMessage(engine: engine, language: resolvedLang) ?? err
            return MushafPlaybackNotice(
                title: RecitationL10n.tr(
                    "reader:playback.unavailable",
                    engine: engine,
                    language: resolvedLang,
                    en: "Playback unavailable",
                    ar: "التشغيل غير متاح"
                ),
                message: resolvedMessage,
                preset: .error
            )
        }

        if numberingMode == .disabled {
            let defaultSurah = RecitationL10n.tr(
                "reader:playback.surah",
                engine: engine,
                language: resolvedLang,
                en: "This surah",
                ar: "هذه السورة"
            )
            let label = (surahName?.isEmpty == false) ? surahName! : defaultSurah
            let title = RecitationL10n.tr(
                "reader:playback.trackingUnavailable",
                engine: engine,
                language: resolvedLang,
                en: "Verse tracking unavailable",
                ar: "تتبّع الآيات غير متاح"
            )
            if let ignored = ignoredStartVerseKey, !ignored.isEmpty {
                return MushafPlaybackNotice(
                    title: title,
                    message: RecitationL10n.tr(
                        "reader:playback.fromBeginning",
                        params: [TranslationParam(key: "surah", value: label)],
                        engine: engine,
                        language: resolvedLang,
                        en: "{{surah}} plays from the beginning without verse tracking for this reciter.",
                        ar: "تُشغّل {{surah}} من البداية دون تتبّع الآيات لهذا القارئ."
                    ),
                    preset: .none
                )
            }
            return MushafPlaybackNotice(
                title: title,
                message: RecitationL10n.tr(
                    "reader:playback.untracked",
                    params: [TranslationParam(key: "surah", value: label)],
                    engine: engine,
                    language: resolvedLang,
                    en: "{{surah}} plays without verse highlighting for this reciter.",
                    ar: "تُشغّل {{surah}} دون تمييز الآيات لهذا القارئ."
                ),
                preset: .none
            )
        }

        return nil
    }

    /// Whether the bar names the repeat: a range, or an endless one. A verse repeated two or three times
    /// is not a "Loop" (the word names the endless choice, `MushafPlayerOptionsSheet.tsx`).
    static func namesRepeat(start: VerseKey, end: VerseKey, verseRepeat: Int, rangeRepeat: Int) -> Bool {
        start != end || verseRepeat == 0 || rangeRepeat == 0
    }

    public static func formatPlaybackInfo(
        surahName: String?,
        verseKey: VerseKey?,
        currentVerseLabel: String? = nil,
        numberingMode: MushafPlaybackNumberingMode = .tracked,
        playbackRate: Float = 1.0,
        repeatRangeStart: VerseKey? = nil,
        repeatRangeEnd: VerseKey? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode? = nil
    ) -> String {
        let resolvedLang = language ?? engine?.currentLanguage() ?? .en
        var parts: [String] = []
        let cleanSurah = (surahName?.isEmpty == false) ? surahName! : nil

        if numberingMode == .disabled {
            let unavailable = RecitationL10n.tr(
                "reader:playback.trackingUnavailable",
                engine: engine,
                language: resolvedLang,
                en: "Verse tracking unavailable",
                ar: "تتبّع الآيات غير متاح"
            )
            if let cleanSurah {
                parts.append("\(cleanSurah) · \(unavailable)")
            } else {
                parts.append(unavailable)
            }
        } else {
            let validVerseLabel: String? = {
                if let explicit = currentVerseLabel, !explicit.isEmpty, !explicit.hasSuffix(":0") {
                    return RecitationL10n.localizeDigits(explicit, language: resolvedLang)
                }
                if let vk = verseKey, vk.ayah > 0 {
                    return RecitationL10n.localizeDigits(vk.keyString, language: resolvedLang)
                }
                return nil
            }()
            if let cleanSurah, let label = validVerseLabel {
                parts.append("\(cleanSurah) \(label)")
            } else if let cleanSurah {
                parts.append(cleanSurah)
            } else if let label = validVerseLabel {
                parts.append(label)
            }
        }

        if abs(playbackRate - 1.0) >= 0.05 {
            let speed = engine.map { engine in
                ListeningFormatting.formattedSpeedOption(playbackRate, engine: engine, language: resolvedLang)
            }
            parts.append(speed ?? ListeningFormatting.formattedSpeed(playbackRate, language: resolvedLang))
        }
        if let start = repeatRangeStart, let end = repeatRangeEnd {
            let startStr = RecitationL10n.localizeDigits(start.keyString, language: resolvedLang)
            let endStr = RecitationL10n.localizeDigits(end.keyString, language: resolvedLang)
            if start == end {
                let loopWord = RecitationL10n.tr(
                    "sheets:repeat.loop",
                    engine: engine,
                    language: resolvedLang,
                    en: "Loop",
                    ar: "تكرار"
                )
                parts.append("\(loopWord) \(startStr)")
            } else {
                parts.append("A–B \(startStr)–\(endStr)")
            }
        }
        return parts.joined(separator: " · ")
    }

    /// The playing verse in the numbers of the mushaf on screen (`currentVerseLabel`, `mushafPlayerStore.ts`),
    /// or nil when it has none there. The session's entry is looked up in Rust, because the player's own
    /// mapping lags behind it while paused, after Next and after a rewayah switch.
    static func verseLabel(
        session: MushafPlaybackSnapshotModel,
        displayed: RewayahId,
        engine: any BayaanEngineProtocol
    ) -> String? {
        guard session.active else { return nil }
        let mapping = try? engine.timingResolveLocalSurahNumbering(
            rewayatId: session.rewayatId,
            surah: session.currentSurah,
            reciterRewayahName: nil,
            mushafRewayah: displayed
        )
        return mapping?.entries.first { $0.entryAyah == session.currentAyah }?.displayLabel
    }

    /// A stored Hafs range in the numbers of the mushaf on screen; nil while they cannot be read.
    @MainActor
    static func repeatRange(
        fromHafs start: VerseKey,
        to end: VerseKey,
        numbering: PlaybackRangeNumbering
    ) -> (start: VerseKey, end: VerseKey)? {
        guard !numbering.isHafsFallback else { return nil }
        return (numbering.firstVerse(holding: start), numbering.lastVerse(holding: end))
    }
}

extension MushafReaderStore {
    /// The start is still loading: a tap on Pause would end it before it is heard, so the button waits
    /// (`disabled={isLoading}`, `MushafPlayerBar.tsx`). Buffering within a surah keeps Pause usable.
    var isAudioStarting: Bool {
        isAudioLoading && player.playbackState.status == .loading
    }
}

// MARK: - VoiceOver Recitation Mark Announcer (`useRecitationMarkAnnouncements.ts` 1:1)

/// Says each new recitation mark once while a take runs: what may have happened, and where.
@MainActor
@Observable
public final class RecitationMarkAnnouncer {
    private var announcedIds: Set<String> = []

    public init() {}

    public func reset() {
        announcedIds.removeAll(keepingCapacity: false)
    }

    public func announceNewMarks(
        _ marks: [RecitationMistakeSelection],
        isTakeActive: Bool = true,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode = .en
    ) {
        let fresh = takeNewMistakes(in: marks, isTakeActive: isTakeActive)
        guard !fresh.isEmpty else { return }
        // One announcement for all of them: a second one would cut the first off.
        let message = fresh
            .map { Self.announcementText(for: $0, engine: engine, language: language) }
            .joined(separator: " ")
        #if os(iOS)
        UIAccessibility.post(notification: .announcement, argument: message)
        #endif
    }

    /// The mistakes not said yet. A corrected mark is forgotten, so the same slip is said again.
    func takeNewMistakes(
        in marks: [RecitationMistakeSelection],
        isTakeActive: Bool
    ) -> [RecitationMistakeSelection] {
        guard isTakeActive else {
            reset()
            return []
        }
        // The controller drops all marks while it has lost the place and brings the same ones back.
        guard !marks.isEmpty else { return [] }
        let standing = marks.filter { $0.status == .mistake }
        let fresh = standing.filter { !announcedIds.contains($0.id) }
        announcedIds = Set(standing.map(\.id))
        return fresh
    }

    public static func announcementText(
        for mark: RecitationMistakeSelection,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode = .en
    ) -> String {
        let kind = RecitationL10n.markKindMessage(
            kind: mark.kind,
            status: mark.status,
            engine: engine,
            language: language
        )
        return "\(kind) \(wordReference(for: mark, engine: engine, language: language))"
    }

    /// Surah, ayah and word of a mark (`recitationMarkRef.ts`).
    private static func wordReference(
        for mark: RecitationMistakeSelection,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        let surah = RecitationL10n.surahDisplayName(mark.surah, engine: engine, language: language)
        let ayah = RecitationL10n.formatNumber(Int(mark.ayah), engine: engine, language: language)
        let word = RecitationL10n.formatNumber(Int(mark.wordPosition), engine: engine, language: language)
        let params = [
            TranslationParam(key: "surah", value: surah),
            TranslationParam(key: "ayah", value: ayah),
            TranslationParam(key: "word", value: word),
        ]
        if mark.isAddedMark {
            return RecitationL10n.tr(
                "sheets:recitationSummary.addedRef",
                params: params,
                engine: engine,
                language: language,
                en: "{{surah}} · ayah {{ayah}} · before word {{word}}",
                ar: "{{surah}} · الآية {{ayah}} · قبل الكلمة {{word}}"
            )
        }
        return RecitationL10n.tr(
            "sheets:recitationSummary.wordRef",
            params: params,
            engine: engine,
            language: language,
            en: "{{surah}} · ayah {{ayah}} · word {{word}}",
            ar: "{{surah}} · الآية {{ayah}} · الكلمة {{word}}"
        )
    }
}

// MARK: - 3-State Mushaf Toolbar (`origin/develop` `app/mushaf.tsx:313-533`)

/// Exact 3-state Mushaf bottom toolbar matching `origin/develop`:
/// 1. **Idle:** `[Search]` — `[Play]` `[Mic (Hafs-only gated!)]` — `[Options]`
/// 2. **Active Audio:** `[Stop]` — **LTR-preserved** `[Prev] [Play/Pause] [Next]` — `[Options]` + playback info pill
/// 3. **Reciting:** `[Stop]` — `[NextAyah (if hidden)] [NextWord (if hidden)] [Mic (#FF3B30)]` — `[Hide/Show Eye]`
public struct MushafToolbarView: View {
    public enum ToolbarMode: Equatable {
        case idle
        case activeAudio
        case reciting
    }

    @Environment(\.bayaanLanguage) private var language

    @Bindable public var store: MushafReaderStore
    public let isRecitationActive: Bool
    public let isRecitationLoading: Bool
    public let recitationStatusText: String?
    public let onOpenSearch: () -> Void
    public let onOpenOptions: () -> Void
    public let onToggleRecitation: (() -> Void)?
    public let onStopRecitation: (() -> Void)?
    public let onPeekNextWord: (() -> Void)?
    public let onPeekNextAyah: (() -> Void)?
    public let onOpenWhichAyah: (() -> Void)?
    public let onOpenRecitationHistory: (() -> Void)?
    public let onOpenRecitationModels: (() -> Void)?

    public init(
        store: MushafReaderStore,
        isRecitationActive: Bool = false,
        isRecitationLoading: Bool = false,
        recitationStatusText: String? = nil,
        onOpenSearch: @escaping () -> Void,
        onOpenOptions: @escaping () -> Void,
        onToggleRecitation: (() -> Void)? = nil,
        onStopRecitation: (() -> Void)? = nil,
        onPeekNextWord: (() -> Void)? = nil,
        onPeekNextAyah: (() -> Void)? = nil,
        onOpenWhichAyah: (() -> Void)? = nil,
        onOpenRecitationHistory: (() -> Void)? = nil,
        onOpenRecitationModels: (() -> Void)? = nil
    ) {
        self.store = store
        self.isRecitationActive = isRecitationActive
        self.isRecitationLoading = isRecitationLoading
        self.recitationStatusText = recitationStatusText
        self.onOpenSearch = onOpenSearch
        self.onOpenOptions = onOpenOptions
        self.onToggleRecitation = onToggleRecitation
        self.onStopRecitation = onStopRecitation
        self.onPeekNextWord = onPeekNextWord
        self.onPeekNextAyah = onPeekNextAyah
        self.onOpenWhichAyah = onOpenWhichAyah
        self.onOpenRecitationHistory = onOpenRecitationHistory
        self.onOpenRecitationModels = onOpenRecitationModels
    }

    public var mode: ToolbarMode {
        if isRecitationActive { return .reciting }
        if store.isAudioActive { return .activeAudio }
        return .idle
    }

    private var resolvedBottomPadding: CGFloat {
        #if os(iOS)
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        let safeBottom = (scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first)?.safeAreaInsets.bottom ?? 0
        // Keep the 48pt floating glass pill cleanly below the bottom page numeral (`78..92pt`)
        // on both 6.1" notch iPhones (iPhone 14) and 6.3" Dynamic Island iPhones (iPhone 16/17 Pro),
        // placing the toolbar at `22..70pt` from the screen bottom with 8pt clear air above it.
        let targetScreenBottomMargin: CGFloat = safeBottom >= 20 ? 22 : 12
        return targetScreenBottomMargin - safeBottom
        #else
        return 12
        #endif
    }

    public var body: some View {
        let theme = store.themeSpec

        VStack(spacing: 8) {
            switch mode {
            case .idle:
                if let refusal = refusalInBar {
                    refusalToolbar(refusal, theme: theme)
                } else {
                    idleToolbar(theme: theme)
                }
            case .activeAudio:
                activeAudioToolbar(theme: theme)
            case .reciting:
                recitingToolbar(theme: theme)
            }
        }
        .background(Color.clear)
        .animation(.easeInOut(duration: 0.20), value: mode)
        .onChange(of: store.audioTimestampError) { _, _ in
            emitPlaybackNoticeIfNeeded()
        }
        .onChange(of: store.audioIgnoredStartVerseKey) { _, _ in
            emitPlaybackNoticeIfNeeded()
        }
        // The same refusal twice in a row keeps the same error.
        .onChange(of: store.audioStartSerial) { _, _ in
            emitPlaybackNoticeIfNeeded()
        }
        .onChange(of: store.audioNumberingMode) { _, _ in
            // A surah asked for from verse 1 skips no verse. RN's player bar says it inline; its toolbar cannot.
            if Self.hasLiquidGlass {
                emitPlaybackNoticeIfNeeded()
            }
        }
    }

    private static var hasLiquidGlass: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    private var refusalInBar: MushafPlaybackErrorCode? {
        MushafPlaybackErrorCode.shownInBar(store.audioTimestampError, liquidGlass: Self.hasLiquidGlass)
    }

    /// Takes the place of the idle buttons (`errorContainer`, `MushafPlayerBar.tsx`).
    private func refusalToolbar(_ refusal: MushafPlaybackErrorCode, theme: MushafReadingThemeSpec) -> some View {
        HStack(spacing: 10) {
            Text(refusal.localizedMessage(engine: store.engine, language: language))
                .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: language))
                .foregroundStyle(theme.text.opacity(0.7))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            changeReciterButton(theme: theme)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 52)
        .mushafLiquidGlass(in: Capsule(), isDark: theme.isDark, interactive: false)
        .padding(.horizontal, 28)
        .padding(.bottom, resolvedBottomPadding)
    }

    private func changeReciterButton(theme: MushafReadingThemeSpec) -> some View {
        Button {
            store.clearAudioTimestampError()
            onOpenOptions()
        } label: {
            Text(tr("reader:playerBar.changeReciterButton", en: "Change Reciter", ar: "تغيير القارئ"))
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                .foregroundStyle(theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(theme.text.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("reader:playerBar.changeReciter", en: "Change reciter", ar: "تغيير القارئ"))
        .accessibilityIdentifier("mushaf_toolbar_change_reciter")
    }

    /// Native iOS 26 Liquid Glass light-mode toolbar symbol ink (`#161915`, `M2_GATE2V_PAGES_R3` `[F-09]`).
    private func toolbarInk(for theme: MushafReadingThemeSpec) -> Color {
        theme.isDark
            ? theme.text
            : Color(.sRGB, red: 22.0 / 255.0, green: 25.0 / 255.0, blue: 21.0 / 255.0, opacity: 1.0)
    }

    // MARK: - State 1: Idle (`[Search]` — `[Play, Mic (Hafs-only)]` — `[Options]`, iOS 26 Liquid Glass)

    private func tr(_ key: String, params: [TranslationParam] = [], en: String, ar: String) -> String {
        RecitationL10n.tr(key, params: params, engine: store.engine, language: language, en: en, ar: ar)
    }

    private func idleToolbar(theme: MushafReadingThemeSpec) -> some View {
        let showMic = store.isRecitationAvailable && onToggleRecitation != nil
        let ink = toolbarInk(for: theme)
        let playLabel = tr("common:actions.play", en: "Play", ar: "تشغيل")
        let searchLabel = tr("common:actions.search", en: "Search", ar: "بحث")
        let optionsLabel = tr("reader:playerBar.playbackOptions", en: "Playback options", ar: "خيارات التشغيل")
        let followLabel = tr("reader:recitation.followMine", en: "Follow my recitation", ar: "تابع تلاوتي")

        return ZStack {
            // Strictly centered Liquid Glass pill (`48pt` height):
            // merged `[Play | Mic]` capsule (`101pt` wide) on Hafs, or `48x48pt` circular `[Play]` on non-Hafs.
            if showMic, let onToggleRecitation {
                HStack(spacing: 7) {
                    Button(action: onOpenOptions) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(ink)
                            .offset(x: language.isRTL ? 1.1 : -1.1)
                            .frame(width: 44, height: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(playLabel)
                    .accessibilityIdentifier("mushaf_toolbar_play")

                    Button(action: onToggleRecitation) {
                        Group {
                            if isRecitationLoading {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(ink)
                            } else {
                                Image(systemName: "mic")
                                    .font(.system(size: 22, weight: .medium))
                                    .foregroundStyle(ink)
                            }
                        }
                        .frame(width: 44, height: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        isRecitationLoading
                            ? tr("reader:recitation.gettingReady", en: "Getting ready…", ar: "جارٍ التجهيز…")
                            : followLabel
                    )
                    .accessibilityIdentifier("mushaf_toolbar_mic")
                }
                .padding(.horizontal, 3)
                .frame(height: 48)
                .mushafLiquidGlass(in: Capsule(), isDark: theme.isDark)
            } else {
                Button(action: onOpenOptions) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(ink)
                        .frame(width: 48, height: 48)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .mushafLiquidGlass(in: Circle(), isDark: theme.isDark)
                .accessibilityLabel(playLabel)
                .accessibilityIdentifier("mushaf_toolbar_play")
            }

            // Leading Search 48pt circular glass pill + Trailing ellipsis.circle 48pt circular glass pill
            HStack {
                Button(action: onOpenSearch) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(ink)
                        .frame(width: 48, height: 48)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .mushafLiquidGlass(in: Circle(), isDark: theme.isDark)
                .accessibilityLabel(searchLabel)
                .accessibilityIdentifier("mushaf_toolbar_search")

                Spacer()

                Button(action: onOpenOptions) {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(ink)
                        .frame(width: 48, height: 48)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .mushafLiquidGlass(in: Circle(), isDark: theme.isDark)
                .accessibilityLabel(optionsLabel)
                .accessibilityIdentifier("mushaf_toolbar_options")
            }
        }
        .frame(height: 48)
        .padding(.horizontal, 28)
        .padding(.bottom, resolvedBottomPadding)
    }

    /// Also named while no verse is recited: during the basmala, before the timings arrive, without tracking.
    private var playingSurahName: String? {
        let surahId = store.activePlayingVerse?.surah ?? store.player.mushafState.currentSurah
        guard let surah = store.surahs.first(where: { $0.id == surahId }) else { return nil }
        return (language == .ar && !surah.nameArabic.isEmpty) ? surah.nameArabic : surah.name
    }

    private var displayedVerseLabel: String? {
        guard store.activePlayingVerse != nil else { return nil }
        return MushafPlaybackNoticeEvaluator.verseLabel(
            session: store.player.mushafState,
            displayed: store.rewayah,
            engine: store.engine
        )
    }

    private var displayedRepeatRange: (start: VerseKey, end: VerseKey)? {
        guard store.hasActiveAbRepeat, let start = store.repeatRangeStart, let end = store.repeatRangeEnd
        else { return nil }
        let shown = MushafPlaybackNoticeEvaluator.repeatRange(
            fromHafs: start,
            to: end,
            numbering: PlaybackRangeNumbering(rewayah: store.rewayah, engine: store.engine)
        )
        guard let shown, MushafPlaybackNoticeEvaluator.namesRepeat(
            start: shown.start,
            end: shown.end,
            verseRepeat: store.verseRepeatCount,
            rangeRepeat: store.rangeRepeatCount
        ) else { return nil }
        return shown
    }

    // MARK: - State 2: Active Audio (`Stop / LTR-Preserved Prev-PlayPause-Next / Options`)

    private func activeAudioToolbar(theme: MushafReadingThemeSpec) -> some View {
        let skipDisabled = store.audioNumberingMode == .disabled
        let ink = toolbarInk(for: theme)
        let surahName = playingSurahName
        let repeatRange = displayedRepeatRange
        let playbackInfo = MushafPlaybackNoticeEvaluator.formatPlaybackInfo(
            surahName: surahName,
            verseKey: store.rewayah == .hafs ? store.activePlayingVerse : nil,
            currentVerseLabel: displayedVerseLabel,
            numberingMode: store.audioNumberingMode,
            playbackRate: store.playbackRate,
            repeatRangeStart: repeatRange?.start,
            repeatRangeEnd: repeatRange?.end,
            engine: store.engine,
            language: language
        )

        return VStack(spacing: 6) {
            if !playbackInfo.isEmpty {
                HStack(spacing: 8) {
                    Text(playbackInfo)
                        .font(BayaanFont.ui(size: 11.5, weight: .semibold, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)

                    Button(action: onOpenOptions) {
                        Text(store.activeReciterName(for: language))
                            .font(BayaanFont.ui(size: 11, weight: .medium, language: language))
                            .foregroundStyle(theme.text)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(theme.pillBackground, in: Capsule())
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .mushafLiquidGlass(in: Capsule(), isDark: theme.isDark, interactive: false)
            }

            ZStack {
                // Strictly LTR-preserved transport order even in RTL app locales (`origin/develop` parity).
                HStack(spacing: 6) {
                    Button {
                        if skipDisabled {
                            emitPlaybackNoticeIfNeeded()
                        } else {
                            store.skipPreviousAyah()
                        }
                    } label: {
                        Image(systemName: "backward.end.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(ink.opacity(skipDisabled ? 0.35 : 1.0))
                            .frame(width: 44, height: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(skipDisabled)
                    .accessibilityLabel(tr("reader:playerBar.previousAyah", en: "Previous ayah", ar: "الآية السابقة"))
                    .accessibilityIdentifier("mushaf_toolbar_prev")

                    Button {
                        store.togglePlayPause()
                    } label: {
                        Group {
                            if store.isAudioLoading {
                                ProgressView()
                                    .tint(ink)
                            } else {
                                Image(systemName: store.isAudioPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 21, weight: .semibold))
                                    .foregroundStyle(ink)
                            }
                        }
                        .frame(width: 44, height: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isAudioStarting)
                    .accessibilityLabel(
                        store.isAudioPlaying
                            ? tr("common:actions.pause", en: "Pause", ar: "إيقاف مؤقت")
                            : tr("common:actions.play", en: "Play", ar: "تشغيل")
                    )
                    .accessibilityIdentifier("mushaf_toolbar_play_pause")

                    Button {
                        if skipDisabled {
                            emitPlaybackNoticeIfNeeded()
                        } else {
                            store.skipNextAyah()
                        }
                    } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(ink.opacity(skipDisabled ? 0.35 : 1.0))
                            .frame(width: 44, height: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(skipDisabled)
                    .accessibilityLabel(tr("reader:playerBar.nextAyah", en: "Next ayah", ar: "الآية التالية"))
                    .accessibilityIdentifier("mushaf_toolbar_next")
                }
                .environment(\.layoutDirection, .leftToRight)
                .padding(.horizontal, 6)
                .frame(height: 48)
                .mushafLiquidGlass(in: Capsule(), isDark: theme.isDark)

                HStack {
                    Button {
                        store.stopPlayback()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(ink)
                            .frame(width: 48, height: 48)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .mushafLiquidGlass(in: Circle(), isDark: theme.isDark)
                    .accessibilityLabel(tr("reader:toolbar.stop", en: "Stop", ar: "إيقاف"))
                    .accessibilityIdentifier("mushaf_toolbar_stop")

                    Spacer()

                    Button(action: onOpenOptions) {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 22, weight: .regular))
                            .foregroundStyle(ink)
                            .frame(width: 48, height: 48)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .mushafLiquidGlass(in: Circle(), isDark: theme.isDark)
                    .accessibilityLabel(tr("reader:playerBar.playbackOptions", en: "Playback options", ar: "خيارات التشغيل"))
                    .accessibilityIdentifier("mushaf_toolbar_options")
                }
            }
            .frame(height: 48)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, resolvedBottomPadding)
    }

    // MARK: - State 3: Reciting (`Stop / NextAyah / NextWord / Mic / HideEye`)

    private func recitingToolbar(theme: MushafReadingThemeSpec) -> some View {
        let listeningRed = Color(red: 1.0, green: 59.0 / 255.0, blue: 48.0 / 255.0) // #FF3B30
        let ink = toolbarInk(for: theme)
        let micA11yLabel: String = {
            if isRecitationLoading {
                return tr("reader:recitation.gettingReady", en: "Getting ready…", ar: "جارٍ التجهيز…")
            }
            if let status = recitationStatusText, !status.isEmpty {
                return tr(
                    "reader:recitation.listeningLabel",
                    params: [TranslationParam(key: "status", value: status)],
                    en: "Listening. {{status}}",
                    ar: "يستمع. {{status}}"
                )
            }
            return tr("reader:recitation.listening", en: "Listening", ar: "يستمع")
        }()

        return ZStack {
            if store.recitationHideText {
                // Exact `app/mushaf.tsx:410-453` hide-text capsule (`~156pt` wide, `spacing: 14`, `paddingHorizontal: 8`,
                // `20pt .medium` chevrons matching native iOS 26 ToolbarItem proportions).
                // Keep physical LTR cluster `[<< nextAyah] [< nextWord] [mic]` so leftward Quran-reading chevrons
                // always point away from the mic toward the next Arabic word/ayah even in RTL app locales.
                HStack(spacing: 14) {
                    Button {
                        onPeekNextAyah?()
                    } label: {
                        Image(systemName: "chevron.left.2")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(ink)
                            .frame(width: 34, height: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr("reader:recitation.nextAyah", en: "Next ayah", ar: "الآية التالية"))
                    .accessibilityIdentifier("mushaf_toolbar_peek_ayah")

                    Button {
                        onPeekNextWord?()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(ink)
                            .frame(width: 44, height: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr("reader:recitation.nextWord", en: "Next word", ar: "الكلمة التالية"))
                    .accessibilityIdentifier("mushaf_toolbar_peek_word")

                    Button {
                        onToggleRecitation?()
                    } label: {
                        Group {
                            if isRecitationLoading {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(listeningRed)
                            } else {
                                Image(systemName: "mic.fill")
                                    .font(.system(size: 22, weight: .medium))
                                    .foregroundStyle(listeningRed)
                            }
                        }
                        .frame(width: 34, height: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(micA11yLabel)
                    .accessibilityIdentifier("mushaf_toolbar_recite_mic")
                }
                .environment(\.layoutDirection, .leftToRight)
                .padding(.horizontal, 8)
                .frame(height: 48)
                .mushafLiquidGlass(in: Capsule(), isDark: theme.isDark)
            } else {
                Button {
                    onToggleRecitation?()
                } label: {
                    Group {
                        if isRecitationLoading {
                            ProgressView()
                                .controlSize(.small)
                                .tint(listeningRed)
                        } else {
                            Image(systemName: "mic.fill")
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(listeningRed)
                        }
                    }
                    .frame(width: 48, height: 48)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .mushafLiquidGlass(in: Circle(), isDark: theme.isDark)
                .accessibilityLabel(micA11yLabel)
                .accessibilityIdentifier("mushaf_toolbar_recite_mic")
            }

            HStack {
                Button {
                    (onStopRecitation ?? onToggleRecitation)?()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(ink)
                        .frame(width: 48, height: 48)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .mushafLiquidGlass(in: Circle(), isDark: theme.isDark)
                .accessibilityLabel(tr("reader:recitation.stopFollowAlong", en: "Stop follow-along", ar: "إيقاف المتابعة"))
                .accessibilityIdentifier("mushaf_toolbar_recite_stop")

                Spacer()

                Button {
                    store.toggleRecitationHideText()
                } label: {
                    Image(systemName: store.recitationHideText ? "eye.slash" : "eye")
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(ink)
                        .frame(width: 48, height: 48)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .mushafLiquidGlass(in: Circle(), isDark: theme.isDark)
                .accessibilityLabel(
                    store.recitationHideText
                        ? tr("reader:recitation.showText", en: "Show text", ar: "إظهار النص")
                        : tr("reader:recitation.hideText", en: "Hide text", ar: "إخفاء النص")
                )
                .accessibilityIdentifier("mushaf_toolbar_hide_eye")
            }
        }
        .frame(height: 48)
        .padding(.horizontal, 28)
        .padding(.bottom, resolvedBottomPadding)
    }

    private func emitPlaybackNoticeIfNeeded() {
        // The bar already shows it.
        guard refusalInBar == nil else { return }
        let numberingMode = MushafPlaybackNoticeEvaluator.noticedNumberingMode(
            store.audioNumberingMode,
            ignoredStartVerseKey: store.audioIgnoredStartVerseKey,
            liquidGlass: Self.hasLiquidGlass
        )
        if let notice = MushafPlaybackNoticeEvaluator.evaluate(
            numberingMode: numberingMode,
            timestampError: store.audioTimestampError,
            ignoredStartVerseKey: store.audioIgnoredStartVerseKey,
            surahName: playingSurahName,
            rewayahLabel: MushafMetadata.shortRewayahLabel(store.rewayah),
            engine: store.engine,
            language: language
        ) {
            store.showToast(title: notice.title, message: notice.message, preset: notice.preset)
        }
    }
}
