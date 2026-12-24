import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Word Study Text & BiDi Formatting Helpers (`irabFormat.ts`, `IrabContent.tsx`, `RasmSection.tsx`)

/// Pure formatting helpers for Word Study I'rab word-reference placeholder substitution,
/// Arabic morphology chip BiDi ordering, and Rasm explanation / source citations.
public enum WordStudyTextFormatter {
    /// Returns `true` when `text` contains any Arabic-script Unicode scalar.
    public nonisolated static func containsArabicScript(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (0x0600...0x06FF).contains(v)
                || (0x0750...0x077F).contains(v)
                || (0x08A0...0x08FF).contains(v)
                || (0xFB50...0xFDFF).contains(v)
                || (0xFE70...0xFEFF).contains(v)
        }
    }

    /// Strips pause (waqf) marks (`U+06D6`–`U+06DB`), rub el hizb (`U+06DE`), and sajdah (`U+06E9`)
    /// while preserving `U+06DC` (small high seen), matching `irabFormat.ts:quotableWord`.
    public nonisolated static func quotableWord(_ text: String) -> String {
        var filtered = String.UnicodeScalarView()
        filtered.reserveCapacity(text.unicodeScalars.count)
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x06D6...0x06DB).contains(v) || v == 0x06DE || v == 0x06E9 {
                continue
            }
            filtered.append(scalar)
        }
        let cleaned = String(filtered)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned
    }

    /// A run of an i'rab or morphology line: plain text, or a quoted word with the word it quotes.
    struct RefPiece {
        let text: String
        var ref: StudyWordRef?
    }

    /// Resolves `{{W}}` (same-verse) and `{{S:A:W}}` (cross-verse) word-reference placeholders
    /// from `verseWords` or `engine.wbwForVerse(...)`, matching `irabFormat.ts:splitRefs`
    /// and `IrabContent.tsx:refText`.
    @MainActor
    public static func resolveWordRefPlaceholders(
        _ text: String,
        verseKey: VerseKey,
        verseWords: [WbwWord],
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode = .en
    ) -> String {
        wordRefPieces(text, verseKey: verseKey, verseWords: verseWords, engine: engine, language: language)
            .map(\.text)
            .joined()
    }

    /// The same line with each quoted word that `canOpen` allows as a link to it, in the accent colour.
    @MainActor
    static func resolveWordRefs(
        _ text: String,
        verseKey: VerseKey,
        verseWords: [WbwWord],
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode,
        linkColor: Color,
        canOpen: (StudyWordRef) -> Bool
    ) -> AttributedString {
        var result = AttributedString()
        let pieces = wordRefPieces(text, verseKey: verseKey, verseWords: verseWords, engine: engine, language: language)
        for piece in pieces {
            var run = AttributedString(piece.text)
            if let ref = piece.ref, canOpen(ref), let url = ref.url {
                run.link = url
                run.foregroundColor = linkColor
                run.inlinePresentationIntent = .stronglyEmphasized
            }
            result.append(run)
        }
        return result
    }

    @MainActor
    static func wordRefPieces(
        _ text: String,
        verseKey: VerseKey,
        verseWords: [WbwWord],
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> [RefPiece] {
        let plain = [RefPiece(text: text)]
        guard text.contains("{{") else { return plain }
        guard let regex = try? NSRegularExpression(pattern: #"\{\{(?:(\d+):(\d+):)?(\d+)\}\}"#) else {
            return plain
        }
        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else { return plain }

        var externalVerseCache: [VerseKey: [WbwWord]] = [:]
        var result: [RefPiece] = []
        result.reserveCapacity(matches.count * 2 + 1)
        var cursor = 0

        for match in matches {
            let fullRange = match.range
            if fullRange.location > cursor {
                let between = NSRange(location: cursor, length: fullRange.location - cursor)
                result.append(RefPiece(text: nsText.substring(with: between)))
            }

            let surahRange = match.range(at: 1)
            let ayahRange = match.range(at: 2)
            let posRange = match.range(at: 3)

            let refVerseKey: VerseKey
            if surahRange.location != NSNotFound,
               ayahRange.location != NSNotFound,
               let s = UInt16(nsText.substring(with: surahRange)),
               let a = UInt16(nsText.substring(with: ayahRange))
            {
                refVerseKey = VerseKey(surah: s, ayah: a)
            } else {
                refVerseKey = verseKey
            }

            let position = posRange.location != NSNotFound
                ? (UInt16(nsText.substring(with: posRange)) ?? 0)
                : 0

            let rawWordText: String? = {
                guard position > 0 else { return nil }
                if refVerseKey == verseKey {
                    if let local = verseWords.first(where: { $0.position == position })?.textUthmani,
                       !local.isEmpty
                    {
                        return local
                    }
                }
                if let cached = externalVerseCache[refVerseKey] {
                    return cached.first(where: { $0.position == position })?.textUthmani
                }
                guard let engine else { return nil }
                let fetched = engine.wbwForVerse(verseKey: refVerseKey, language: nil)
                externalVerseCache[refVerseKey] = fetched
                return fetched.first(where: { $0.position == position })?.textUthmani
            }()

            let quoted: String
            if let rawWordText {
                let cleaned = quotableWord(rawWordText)
                if !cleaned.isEmpty {
                    quoted = "«\(cleaned)»"
                } else {
                    quoted = fallbackWordLabel(position: position, engine: engine, language: language)
                }
            } else {
                quoted = fallbackWordLabel(position: position, engine: engine, language: language)
            }

            let ref = StudyWordRef(verseKey: refVerseKey, position: position)
            if refVerseKey == verseKey {
                result.append(RefPiece(text: quoted, ref: ref))
            } else {
                let refLabel = ListeningFormatting.localizeDigits(refVerseKey.keyString, language: language)
                let otherRef = BayaanPlayerStudyL10n.tWith(
                    "sheets:irab.otherVerseRef",
                    params: [
                        TranslationParam(key: "word", value: quoted),
                        TranslationParam(key: "verse", value: refLabel),
                    ],
                    engine: engine,
                    language: language,
                    en: "\(quoted) (\(refLabel))",
                    ar: "\(quoted) (\(refLabel))"
                )
                result.append(RefPiece(text: "\u{2068}\(otherRef)\u{2069}", ref: ref))
            }

            cursor = fullRange.location + fullRange.length
        }

        if cursor < nsText.length {
            result.append(RefPiece(text: nsText.substring(from: cursor)))
        }
        return result
    }

    @MainActor
    private static func fallbackWordLabel(
        position: UInt16,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        let digits = ListeningFormatting.localizeDigits("\(position)", language: language)
        return BayaanPlayerStudyL10n.tWith(
            "sheets:irab.wordN",
            params: [TranslationParam(key: "n", value: digits)],
            engine: engine,
            language: language,
            en: "word \(digits)",
            ar: "الكلمة \(digits)"
        )
    }

    /// Formats a `label: value` morphology chip so Arabic-script chips keep natural RTL colon binding
    /// (`الأصل المعجمي: ذلك`) instead of inverting in an English LTR UI (`ذلك :الأصل المعجمي`).
    public nonisolated static func formatMorphChipText(label: String, value: String) -> String {
        if containsArabicScript(label) || containsArabicScript(value) {
            return "\u{200F}\(label)\u{200F}: \u{2068}\(value)\u{2069}"
        }
        return "\(label): \(value)"
    }

    /// Keeps LTR Rasm explanation sentences starting with Arabic letters (e.g. `"ا is not written in the mushaf."`)
    /// anchored in LTR base direction so trailing punctuation never jumps to the left edge.
    public nonisolated static func formatRasmExplanation(_ text: String, isRTL: Bool) -> String {
        guard !isRTL, !text.isEmpty else { return text }
        guard containsArabicScript(text) else { return text }
        var output = "\u{200E}"
        output.reserveCapacity(text.count + 8)
        var inArabicRun = false
        for scalar in text.unicodeScalars {
            let v = scalar.value
            let isArabic = (0x0600...0x06FF).contains(v)
                || (0x0750...0x077F).contains(v)
                || (0x08A0...0x08FF).contains(v)
                || (0xFB50...0xFDFF).contains(v)
                || (0xFE70...0xFEFF).contains(v)
            if isArabic && !inArabicRun {
                output.append("\u{2068}")
                inArabicRun = true
            } else if !isArabic && inArabicRun {
                output.append("\u{2069}")
                inArabicRun = false
            }
            output.unicodeScalars.append(scalar)
        }
        if inArabicRun {
            output.append("\u{2069}")
        }
        return output
    }

    /// Formats the canonical Rasm source attribution matching `RasmSection.tsx:75-77`: the publisher the
    /// data came through, or the source's own name and author when it names none.
    @MainActor
    public static func formatRasmSourceCitation(
        sources: [WordStudySourceModel],
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String? {
        guard let src = sources.sorted(by: { ($0.ord, $0.id) < ($1.ord, $1.id) }).first else {
            return nil
        }
        let name = language.isRTL
            ? (src.nameAr.isEmpty ? src.nameEn : src.nameAr)
            : (src.nameEn.isEmpty ? src.nameAr : src.nameEn)
        let author = language.isRTL
            ? (src.authorAr.isEmpty ? src.authorEn : src.authorAr)
            : (src.authorEn.isEmpty ? src.authorAr : src.authorEn)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAuthor = author.trimmingCharacters(in: .whitespacesAndNewlines)
        var via = WordStudyCitation.via(of: src, isRTL: language.isRTL)
        if via.isEmpty, !trimmedName.isEmpty {
            via = trimmedAuthor.isEmpty ? trimmedName : "\(trimmedName) — \(trimmedAuthor)"
        }
        guard !via.isEmpty else { return nil }
        let isolatedVia = "\u{2068}\(via)\u{2069}"
        return BayaanPlayerStudyL10n.tWith(
            "sheets:wordStudy.rasm.sources",
            params: [TranslationParam(key: "source", value: isolatedVia)],
            engine: engine,
            language: language,
            en: "Standard spelling from \(isolatedVia).",
            ar: "الرسم الإملائي من \(isolatedVia)."
        )
    }
}

// MARK: - Word-by-Word Study View (`origin/develop` WBWContent.tsx)

/// Interactive Word-by-Word drill-in screen:
/// - Shows `"Word-by-word shown in Hafs"` disclosure badge on non-Hafs rewayat
/// - Hides transliteration whenever `rewayah != .hafs` (`mushaf_contract_reference.json:479`)
/// - RTL `HafsWordGridView` playing 1-based word-only audio (`https://audio.qurancdn.com/wbw/{S3}_{A3}_{P3}.mp3`)
/// - Focused word card with morphology pills and `"Word Study →"` button (Back returns to WBW).
public struct WordByWordStudyView: View {
    public let verseKey: VerseKey
    public let rewayah: RewayahId
    public let words: [WbwWord]
    public let wordStudy: WordStudyBundleModel?
    public let language: LanguageCode
    public let tajweedEnabled: Bool
    public let tajweedSpansByPosition: [UInt16: [LineTajweedSpanModel]]
    public let fontScale: Float
    public let themeSpec: MushafReadingThemeSpec
    public let initialSelectedPosition: UInt16?
    public let engine: (any BayaanEngineProtocol)?
    /// The mushaf's own words, their tajweed and the names of Allah. Without it the words are the
    /// word-by-word ones and no name is coloured.
    public let dataSource: (any MushafStudyDataSource)?
    public let onPlayWordAudio: (WbwWord) -> Void
    public let onOpenWordDetail: (UInt16) -> Void

    @State private var selectedPosition: UInt16?

    public init(
        verseKey: VerseKey,
        rewayah: RewayahId = .hafs,
        words: [WbwWord],
        wordStudy: WordStudyBundleModel?,
        language: LanguageCode,
        tajweedEnabled: Bool,
        tajweedSpansByPosition: [UInt16: [LineTajweedSpanModel]] = [:],
        fontScale: Float,
        themeSpec: MushafReadingThemeSpec,
        initialSelectedPosition: UInt16? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        dataSource: (any MushafStudyDataSource)? = nil,
        onPlayWordAudio: @escaping (WbwWord) -> Void,
        onOpenWordDetail: @escaping (UInt16) -> Void
    ) {
        self.verseKey = verseKey
        self.rewayah = rewayah
        self.words = words
        self.wordStudy = wordStudy
        self.language = language
        self.tajweedEnabled = tajweedEnabled
        self.tajweedSpansByPosition = tajweedSpansByPosition
        self.fontScale = fontScale
        self.themeSpec = themeSpec
        self.initialSelectedPosition = initialSelectedPosition
        self.engine = engine
        self.dataSource = dataSource
        self.onPlayWordAudio = onPlayWordAudio
        self.onOpenWordDetail = onOpenWordDetail
        self._selectedPosition = State(initialValue: initialSelectedPosition ?? words.first?.position)
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    private var annotatedPositions: Set<UInt16> {
        var set = Set<UInt16>()
        wordStudy?.gharibEntries.forEach { if let from = $0.wordFrom { set.insert(from) } }
        wordStudy?.rasmNotes.filter { $0.basis.isShown }.forEach { set.insert($0.wordFrom) }
        return set
    }

    private var effectiveTajweed: Bool {
        tajweedEnabled && rewayah == .hafs
    }

    public var body: some View {
        // The reader's Word by Word options; the transliteration is Hafs's alone.
        let aids = WordReadingAids.of(language, engine: engine)
        let showTranslation = aids.wbwShowTranslation
        let showTransliteration = aids.wbwShowTransliteration && rewayah == .hafs
        let activePos = selectedPosition ?? words.first?.position
        let selectedWord = words.first { $0.position == activePos }
        let selectedIrab = wordStudy?.irabWords.first { $0.position == activePos }
        let style = StudyArabicStyle(engine: engine)
        let divineNames = style.divineNamePositions(in: words, source: dataSource as? any VerseTextAllahNameSource)
        let mushafTexts = MushafWordText.texts(of: words, source: dataSource)
        let drawnSpans = tajweedSpans(of: mushafTexts)

        if words.isEmpty {
            EmptyStudyStateCard(
                title: tr("sheets:verseActions.wordByWord", en: "Word by Word", ar: "كلمة بكلمة"),
                message: tr("sheets:wordView.noWords", en: "Word data isn't available for this verse.", ar: "لا تتوفر بيانات الكلمات لهذه الآية."),
                themeSpec: themeSpec
            )
        } else {
            let localizedVerseKey = ListeningFormatting.localizeDigits(verseKey.keyString, language: language)
            VStack(alignment: .leading, spacing: 12) {
                if rewayah != .hafs {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 12, weight: .semibold))
                        Text("\(tr("player:verse.wbwHafsNotice", en: "Word-by-word shown in Hafs", ar: "يُعرض كلمة بكلمة وفق رواية حفص")) · \(localizedVerseKey)")
                            .font(BayaanFont.ui(size: 12, weight: .medium, language: language))
                    }
                    .foregroundStyle(themeSpec.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(themeSpec.text.opacity(0.08), in: Capsule())
                    .accessibilityIdentifier("wbw_hafs_disclosure")
                }

                HafsWordGridView(
                    words: words,
                    selectedWordPosition: activePos,
                    themeSpec: themeSpec,
                    language: language,
                    showTranslation: showTranslation,
                    showTransliteration: showTransliteration,
                    tajweedEnabled: effectiveTajweed,
                    tajweedSpansByPosition: drawnSpans,
                    fontScale: fontScale,
                    annotatedPositions: annotatedPositions,
                    arabicStyle: style,
                    divineNamePositions: divineNames,
                    mushafTexts: mushafTexts,
                    onWordPress: { tapped in
                        selectedPosition = tapped.position
                        onPlayWordAudio(tapped)
                    }
                )
                .padding(12)
                .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                )

                if let selectedWord {
                    let wordOfLabel = BayaanPlayerStudyL10n.tWith(
                        "sheets:irab.wordOf",
                        params: [
                            TranslationParam(key: "n", value: ListeningFormatting.localizeDigits("\(selectedWord.position)", language: language)),
                            TranslationParam(key: "total", value: ListeningFormatting.localizeDigits("\(words.count)", language: language)),
                        ],
                        engine: engine,
                        language: language,
                        en: "Word {{n}} of {{total}}",
                        ar: "الكلمة {{n}} من {{total}}"
                    )
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(language == .ar ? wordOfLabel : wordOfLabel.uppercased())
                                    .font(BayaanFont.ui(size: 10, weight: .semibold, language: language))
                                    .tracking(BayaanTypographyRegistry.safeTracking(1.1, for: language))
                                    .foregroundStyle(themeSpec.textSecondary.opacity(0.70))
                                if showTranslation && !selectedWord.translation.trimmingCharacters(in: .whitespaces).isEmpty {
                                    Text(selectedWord.translation.trimmingCharacters(in: .whitespaces))
                                        .font(BayaanFont.ui(size: 15, weight: .semibold, language: language))
                                        .foregroundStyle(themeSpec.text)
                                }
                                if showTransliteration && !selectedWord.transliteration.trimmingCharacters(in: .whitespaces).isEmpty {
                                    Text(selectedWord.transliteration.trimmingCharacters(in: .whitespaces))
                                        .font(BayaanFont.ui(size: 12.5, weight: .regular, language: language))
                                        .foregroundStyle(themeSpec.textSecondary)
                                }
                            }
                            Spacer()
                            focusedArabic(
                                selectedWord,
                                mushafText: mushafTexts[selectedWord.position],
                                spans: drawnSpans[selectedWord.position] ?? [],
                                style: style,
                                isDivineName: divineNames.contains(selectedWord.position)
                            )
                        }

                        if let morph = selectedIrab?.morph, !morph.isEmpty {
                            RtlFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                                ForEach(morph) { fact in
                                    let resolvedValue = WordStudyTextFormatter.resolveWordRefPlaceholders(
                                        fact.value,
                                        verseKey: verseKey,
                                        verseWords: words,
                                        engine: engine,
                                        language: language
                                    )
                                    let isArabicChip = WordStudyTextFormatter.containsArabicScript(fact.label)
                                        || WordStudyTextFormatter.containsArabicScript(resolvedValue)
                                    let chipText = WordStudyTextFormatter.formatMorphChipText(
                                        label: fact.label,
                                        value: resolvedValue
                                    )
                                    Text(chipText)
                                        .font(BayaanFont.ui(size: 12, weight: .regular, language: isArabicChip ? .ar : language))
                                        .foregroundStyle(themeSpec.text)
                                        .environment(\.layoutDirection, isArabicChip ? .rightToLeft : (language.isRTL ? .rightToLeft : .leftToRight))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(themeSpec.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                        }

                        HStack(spacing: 8) {
                            playButton(for: selectedWord)

                            Button {
                                onOpenWordDetail(selectedWord.position)
                            } label: {
                                HStack(spacing: 5) {
                                    Text(tr("sheets:verseActions.wordStudy", en: "Word Study", ar: "دراسة الكلمات"))
                                    Image(systemName: "arrow.forward")
                                        .font(.system(size: 11.5, weight: .semibold))
                                }
                                .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                                .foregroundStyle(themeSpec.text)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(themeSpec.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .bayaanPointerHover(cornerRadius: 10)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                    .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                    )
                }
            }
            .onDisappear {
                WordPronunciationPlayer.shared.leaveWord(engine: engine)
            }
        }
    }

    /// The caller's spans are of the word-by-word text; a mushaf text takes its own.
    private func tajweedSpans(of mushafTexts: [UInt16: String]) -> [UInt16: [LineTajweedSpanModel]] {
        guard effectiveTajweed, let dataSource else { return tajweedSpansByPosition }
        var spans = tajweedSpansByPosition
        for word in words {
            guard let text = mushafTexts[word.position] else { continue }
            spans[word.position] = dataSource.getWordTajweedSpans(
                verseKey: word.verseKey,
                wordPosition: word.position,
                text: text,
                darkMode: themeSpec.isDark
            )
        }
        return spans
    }

    private func focusedArabic(
        _ word: WbwWord,
        mushafText: String?,
        spans: [LineTajweedSpanModel],
        style: StudyArabicStyle,
        isDivineName: Bool
    ) -> some View {
        let size = style.size(.grid)
        let text = style.attributedWord(
            mushafText ?? word.textUthmani,
            isDivineName: isDivineName,
            tajweedSpans: spans,
            tajweedEnabled: effectiveTajweed,
            theme: themeSpec
        )
        return Text(text)
            .font(style.font(size: size, isMushafText: mushafText != nil))
            .studyArabicWeight(style.weight, size: size)
            .environment(\.layoutDirection, .rightToLeft)
    }

    private func playButton(for word: WbwWord) -> some View {
        let phase = WordPronunciationPlayer.shared.state.phase(verseKey: word.verseKey, position: word.position)
        let playTheWord = tr("sheets:wordView.playWord", en: "Play the word", ar: "تشغيل الكلمة")
        let label = WordPlayLabel(
            phase: phase,
            idleTitle: playTheWord,
            idleIcon: "speaker.wave.2.fill",
            engine: engine,
            language: language
        )
        return Button {
            if phase.isActive {
                WordPronunciationPlayer.shared.stop(engine: engine)
            } else {
                onPlayWordAudio(word)
            }
        } label: {
            label
                .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                .foregroundStyle(themeSpec.text)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(themeSpec.text.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .bayaanPointerHover(cornerRadius: 10)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(playTheWord)
        .accessibilityValue(label.title)
    }
}

/// The text and icon of a word's Play button: a spinner while its clip loads, Pause while it plays and
/// "Couldn't play" after a failure (`WordCard.tsx`, `PlayPill`).
private struct WordPlayLabel: View {
    let phase: WordAudioPhase
    let idleTitle: String
    let idleIcon: String
    let engine: (any BayaanEngineProtocol)?
    let language: LanguageCode

    var title: String {
        switch phase {
        case .idle:
            return idleTitle
        case .loading:
            return BayaanPlayerStudyL10n.t("common:status.loading", engine: engine, language: language, en: "Loading…", ar: "جارٍ التحميل…")
        case .playing:
            return BayaanPlayerStudyL10n.t("common:actions.pause", engine: engine, language: language, en: "Pause", ar: "إيقاف مؤقت")
        case .failed:
            return BayaanPlayerStudyL10n.t("sheets:wordView.audioFailed", engine: engine, language: language, en: "Couldn't play", ar: "تعذّر التشغيل")
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            if phase == .loading {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: phase == .playing ? "pause.fill" : idleIcon)
            }
            Text(title)
        }
    }
}

// MARK: - Complete `origin/develop` Word Study View (`WordStudyContent.tsx` 1:1)

/// Complete `origin/develop` Word Study (`دراسة الكلمات`) experience:
/// - **BOTH internal tabs**: `'words'` (Words) AND `'books'` (I'rab Books, lazily loaded on first open)
/// - Multi-verse selection chips when studying a dragged range
/// - Interactive `HafsWordGridView` (`selectOnTap = true`) + `"Whole Verse"` / `"Single Word"` toggle
/// - Complete `WordCard`:
///   - Header calligraphy (Tajweed Hafs-only) + Hafs chip for non-Hafs + transliteration (Hafs-only) & meaning + 1-based word audio Play pill
///   - **Readings Section**: how all 8 bundled rewayat read the word, drawn for every word (from Rust `WordReadingSlotModel`, marking Current, diff bar `rgba(255,107,53,0.30)`, Silah `#8A4FFF`)
///   - **Collapsible I'rab** + Agreed badge
///   - **Collapsible Morphology** (tappable Root chip -> Root Search, Lemma, expandable Show more)
///   - **Inline Gharib al-Quran** (Arabic lexicon for focused word + classical source attribution)
///   - **Inline Rasm al-Uthmani** (Mushaf vs standard orthography for focused word + explanation)
/// - **Fixed RTL Word Stepper Footer** (`Next` on physical Left, `Prev` on physical Right, VoiceOver announcements).
public struct WordStudyContentView: View {
    @Bindable public var store: VerseStudyStore
    public let language: LanguageCode
    public let tajweedEnabled: Bool
    public let themeSpec: MushafReadingThemeSpec
    public let onPlayWordAudio: (WbwWord) -> Void

    @State private var irabExpanded: Bool = true
    @State private var morphExpanded: Bool = true
    @State private var morphShowMore: Bool = false
    @State private var expandedGharibIds: Set<String> = []
    @State private var expandedPassageKeys: Set<String> = []
    @State private var readingsAttempt: Int = 0
    @State private var bookGroupsCache = IrabBookGroupsCache()

    public init(
        store: VerseStudyStore,
        language: LanguageCode,
        tajweedEnabled: Bool,
        themeSpec: MushafReadingThemeSpec,
        onPlayWordAudio: @escaping (WbwWord) -> Void
    ) {
        self.store = store
        self.language = language
        self.tajweedEnabled = tajweedEnabled
        self.themeSpec = themeSpec
        self.onPlayWordAudio = onPlayWordAudio
    }

    private var activeWords: [WbwWord] {
        store.wbwWords
    }

    private var activeIrabWords: [IrabWordModel] {
        store.wordStudyWordsTab?.irabWords ?? store.wordStudy?.irabWords ?? []
    }

    private var activeGharibEntries: [GharibEntryModel] {
        store.wordStudyWordsTab?.gharibEntries ?? store.wordStudy?.gharibEntries ?? []
    }

    private var activeRasmNotes: [RasmNoteModel] {
        (store.wordStudyWordsTab?.rasmNotes ?? store.wordStudy?.rasmNotes ?? []).filter { $0.basis.isShown }
    }

    private var orderedPositions: [UInt16] {
        let positions = store.orderedWordPositions
        return positions.isEmpty ? [1] : positions
    }

    private var currentPosition: UInt16 {
        store.selectedWordPosition ?? orderedPositions.first ?? 1
    }

    private var annotatedPositions: Set<UInt16> {
        var set = Set<UInt16>()
        activeGharibEntries.forEach { if let f = $0.wordFrom { set.insert(f) } }
        activeRasmNotes.forEach { set.insert($0.wordFrom) }
        return set
    }

    private var effectiveTajweed: Bool {
        tajweedEnabled && store.rewayah == .hafs
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: store.engine, language: language, en: en, ar: ar)
    }

    private func localizedVerseRef(_ rawKey: String) -> String {
        let digits = ListeningFormatting.localizeDigits(rawKey, language: language)
        if store.rewayah == .hafs {
            return digits
        }
        return BayaanPlayerStudyL10n.tWith(
            "sheets:irab.hafsVerse",
            params: [TranslationParam(key: "verse", value: digits)],
            engine: store.engine,
            language: language,
            en: "Hafs {{verse}}",
            ar: "حفص {{verse}}"
        )
    }

    private var verseCaption: String {
        localizedVerseRef(store.verseKey.keyString)
    }

    private var readingAids: ReadingAidsSettingsModel {
        WordReadingAids.of(language, engine: store.engine)
    }

    // MARK: - Words quoted in i'rab and morphology lines

    /// The line with its quoted words of the selection as links, which `wordLinkAction` opens.
    private func linkedText(_ text: String) -> AttributedString {
        let shownVerse = store.verseKey
        let positions = orderedPositions
        let selection = store.hafsKeys
        return WordStudyTextFormatter.resolveWordRefs(
            text,
            verseKey: shownVerse,
            verseWords: activeWords,
            engine: store.engine,
            language: language,
            linkColor: themeSpec.accent,
            canOpen: { $0.canOpen(shownVerse: shownVerse, positions: positions, selection: selection) }
        )
    }

    private func openWord(_ ref: StudyWordRef) {
        if ref.verseKey != store.verseKey {
            store.selectStudyVerse(ref.verseKey)
        }
        store.selectWord(position: ref.position)
    }

    private var wordLinkAction: OpenURLAction {
        OpenURLAction { url in
            guard let ref = StudyWordRef(url: url) else { return .systemAction }
            openWord(ref)
            return .handled
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Internal tabs: 'words' vs 'books' (exact `WordStudyContent.tsx:599-609`)
                    HStack(spacing: 4) {
                        ForEach(WordStudyInternalTab.allCases) { tab in
                            let selected = store.wordStudyTab == tab
                            Button {
                                store.selectWordStudyTab(tab)
                            } label: {
                                Text(tab.localizedTitle(engine: store.engine, language: language))
                                    .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                                    .foregroundStyle(selected ? themeSpec.text : themeSpec.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(
                                        selected ? themeSpec.text.opacity(0.14) : .clear,
                                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    )
                                    .bayaanPointerHover(cornerRadius: 9)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("word_study_tab_\(tab == .words ? "words" : "books")")
                        }
                    }
                    .padding(4)
                    .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                    )

                    if store.wordStudyTab == .words {
                        wordsTabContent
                    } else {
                        booksTabContent
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }

            // Fixed RTL Word Stepper Footer (`WordStudyContent.tsx:612-639`)
            if store.wordStudyTab == .words && !store.wordStudyShowAll && !activeWords.isEmpty {
                rtlWordStepperFooter
            }
        }
        .environment(\.openURL, wordLinkAction)
        .onAppear {
            syncWordStudyKeyboardLayer()
        }
        .onChange(of: store.wordStudyTab) { _, _ in
            leaveWordAudio()
            syncWordStudyKeyboardLayer()
        }
        .onChange(of: store.wordStudyShowAll) { _, _ in
            leaveWordAudio()
            syncWordStudyKeyboardLayer()
        }
        .onChange(of: store.selectedWordPosition) { _, _ in
            leaveWordAudio()
            syncWordStudyKeyboardLayer()
        }
        .onChange(of: store.wbwWords.count) { _, _ in
            syncWordStudyKeyboardLayer()
        }
        .onChange(of: store.verseKey) { _, _ in
            leaveWordAudio()
            syncWordStudyKeyboardLayer()
        }
        .onDisappear {
            leaveWordAudio()
            BayaanKeyCommandRegistry.shared.removeLayer(.wordStudy)
        }
    }

    /// A word's clip stops when its card is left.
    private func leaveWordAudio() {
        WordPronunciationPlayer.shared.leaveWord(engine: store.engine)
    }

    /// Tajweed of the grid's words as they are drawn.
    private func gridTajweedSpans(_ mushafTexts: [UInt16: String]) -> [UInt16: [LineTajweedSpanModel]] {
        guard effectiveTajweed else { return [:] }
        var spans: [UInt16: [LineTajweedSpanModel]] = [:]
        for word in activeWords {
            spans[word.position] = store.rustWordTajweedSpans(
                forText: mushafTexts[word.position] ?? word.textUthmani,
                verseKey: word.verseKey,
                wordPosition: word.position,
                darkMode: themeSpec.isDark
            )
        }
        return spans
    }

    private var arabicStyle: StudyArabicStyle {
        StudyArabicStyle(engine: store.engine)
    }

    private func divineNamePositions(_ style: StudyArabicStyle, in words: [WbwWord]) -> Set<UInt16> {
        style.divineNamePositions(in: words, source: store.dataSource as? any VerseTextAllahNameSource)
    }

    private func syncWordStudyKeyboardLayer() {
        // Layer 6 (`WordStudyContent.tsx:341-366`): bind RTL ← (Next Word) / → (Previous Word).
        // Keep layer installed with `enabled: false` on Books tab or Whole Verse mode so arrow keys
        // remain captured and never leak through to underlying Mushaf page turns or FullPlayer seek.
        let isStepperActive = store.wordStudyTab == .words
            && !store.wordStudyShowAll
            && !activeWords.isEmpty
        let step = store.wordStepPosition
        let canNext = isStepperActive && step.canNext
        let canPrevious = isStepperActive && step.canPrevious
        BayaanKeyCommandRegistry.shared.setWordStudyLayer(
            active: true,
            canNext: canNext,
            canPrevious: canPrevious
        ) { delta in
            if let steppedWord = store.stepWord(delta: delta) {
                let after = store.wordStepPosition
                announceWordStep(steppedWord, index: after.number, total: after.total)
            }
            syncWordStudyKeyboardLayer()
        }
    }

    // MARK: - Tab 1: 'words'

    @ViewBuilder
    private var wordsTabContent: some View {
        // Multi-verse range chips (`WordStudyContent.tsx:428-442`)
        if store.hafsKeys.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(store.hafsKeys) { vk in
                        let selected = vk == store.verseKey
                        let chipLabel = localizedVerseRef(vk.keyString)
                        Button {
                            store.selectStudyVerse(vk)
                        } label: {
                            Text(chipLabel)
                                .font(BayaanFont.ui(size: 12.5, weight: .semibold, language: language))
                                .foregroundStyle(selected ? themeSpec.text : themeSpec.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    selected ? themeSpec.text.opacity(0.15) : themeSpec.text.opacity(0.06),
                                    in: Capsule()
                                )
                                .bayaanPointerHover(cornerRadius: 16)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .environment(\.layoutDirection, .rightToLeft)
        } else if store.rewayah != .hafs {
            Text(verseCaption)
                .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                .foregroundStyle(themeSpec.text)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(themeSpec.text.opacity(0.08), in: Capsule())
        }

        if activeWords.isEmpty {
            EmptyStudyStateCard(
                title: tr("sheets:verseActions.wordStudy", en: "Word Study", ar: "دراسة الكلمات"),
                message: tr("sheets:wordView.noWords", en: "Word data isn't available for this verse.", ar: "لا تتوفر بيانات الكلمات لهذه الآية."),
                themeSpec: themeSpec
            )
        } else {
            let style = arabicStyle
            let mushafTexts = MushafWordText.texts(of: activeWords, source: store.dataSource)
            // Interactive RTL Hafs word grid (`selectOnTap = true`)
            HafsWordGridView(
                words: activeWords,
                selectedWordPosition: store.wordStudyShowAll ? nil : currentPosition,
                themeSpec: themeSpec,
                language: language,
                showTranslation: false,
                showTransliteration: false,
                tajweedEnabled: effectiveTajweed,
                tajweedSpansByPosition: gridTajweedSpans(mushafTexts),
                fontScale: store.fontScale,
                annotatedPositions: annotatedPositions,
                arabicStyle: style,
                divineNamePositions: divineNamePositions(style, in: activeWords),
                mushafTexts: mushafTexts,
                onWordPress: { tapped in
                    store.selectWord(position: tapped.position)
                }
            )
            .padding(12)
            .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
            )

            // Mode toggle row: hint + Whole Verse / Single Word pill
            HStack {
                Text(
                    store.wordStudyShowAll
                        ? "\(tr("sheets:irab.showAll", en: "Whole verse", ar: "الآية كاملة")) · \(verseCaption)"
                        : tr("sheets:wordView.tapWord", en: "Tap a word to study it", ar: "اضغط على كلمة لدراستها")
                )
                .font(BayaanFont.ui(size: 12, weight: .regular, language: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                Spacer()
                Button {
                    store.wordStudyShowAll.toggle()
                } label: {
                    Text(
                        store.wordStudyShowAll
                            ? tr("sheets:irab.showWord", en: "One word", ar: "كلمة واحدة")
                            : tr("sheets:irab.showAll", en: "Whole verse", ar: "الآية كاملة")
                    )
                    .font(BayaanFont.ui(size: 11.5, weight: .semibold, language: language))
                    .foregroundStyle(themeSpec.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(themeSpec.text.opacity(0.06), in: Capsule())
                    .bayaanPointerHover(cornerRadius: 14)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("word_study_whole_verse_toggle")
            }

            if store.wordStudyShowAll {
                wholeVerseCompactCards
            } else {
                focusedWordCard
            }

            Text(
                tr(
                    "sheets:irab.sources",
                    en: "Word i'rab generated from The Quranic Treebank (built on the Quranic Arabic Corpus, University of Leeds) and cross-checked word by word against MASAQ (University of Jordan). Where the two read a word differently, the other reading is shown as «وجه آخر». Morphology (root, pattern, verb form, number and gender) is from the same corpus; occurrence counts are over the whole Quran. Shown for the Hafs text.",
                    ar: "إعراب الكلمات مولَّد من «شجرة الإعراب القرآنية» المبنية على المدونة القرآنية العربية بجامعة ليدز، ومُقابَل كلمةً كلمةً بمدونة «مسق» بالجامعة الأردنية. وحيث اختلف التحليلان في كلمة عُرض القول الآخر بعنوان «وجه آخر». والصرف (الجذر والوزن والبناء والعدد والجنس) من المدونة نفسها، وأعداد الورود محسوبة على القرآن كله. الإعراب على رواية حفص."
                )
            )
            .font(BayaanFont.ui(size: 11, weight: .regular, language: language))
            .foregroundStyle(themeSpec.textSecondary.opacity(0.60))
            .padding(.top, 4)
        }
    }

    @ViewBuilder
    private var wholeVerseCompactCards: some View {
        let irabByPos = Dictionary(activeIrabWords.map { ($0.position, $0) }, uniquingKeysWith: { first, _ in first })
        let showTranslation = readingAids.wbwShowTranslation
        let style = arabicStyle
        // The compact card takes the mushaf face and size only (`WordCard.tsx`, `compactWord`).
        let mushafTexts = MushafWordText.texts(of: activeWords, source: store.dataSource)
        let size = style.size(.compact)
        let mushafFont = style.font(size: size, isMushafText: true)
        let plainFont = style.font(size: size, isMushafText: false)
        ForEach(orderedPositions, id: \.self) { pos in
            compactCard(
                pos,
                irab: irabByPos[pos],
                showTranslation: showTranslation,
                mushafText: mushafTexts[pos],
                wordFont: mushafTexts[pos] == nil ? plainFont : mushafFont
            )
        }
    }

    /// One word of the whole-verse list; a tap studies it.
    private func compactCard(
        _ pos: UInt16,
        irab: IrabWordModel?,
        showTranslation: Bool,
        mushafText: String?,
        wordFont: Font
    ) -> some View {
        compactCardContent(pos, irab: irab, showTranslation: showTranslation, mushafText: mushafText, wordFont: wordFont)
            .padding(12)
            .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
            )
            .bayaanPointerHover(cornerRadius: 12)
            // Not a Button: the links in the i'rab lines would take no taps inside its label.
            .contentShape(Rectangle())
            .onTapGesture { store.selectWord(position: pos) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { store.selectWord(position: pos) }
    }

    private func compactCardContent(
        _ pos: UInt16,
        irab: IrabWordModel?,
        showTranslation: Bool,
        mushafText: String?,
        wordFont: Font
    ) -> some View {
        let wbw = activeWords.first { $0.position == pos }
        let posDigits = ListeningFormatting.localizeDigits("\(pos)", language: language)
        let meaning = showTranslation ? (wbw?.translation.trimmingCharacters(in: .whitespaces) ?? "") : ""

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("#\(posDigits)")
                    .font(BayaanFont.ui(size: 11.5, weight: .semibold, language: language))
                    .foregroundStyle(themeSpec.textSecondary.opacity(0.70))
                Spacer()
                Text(mushafText ?? wbw?.textUthmani ?? "الكلمة \(MushafMetadata.toEasternArabicDigits(Int(pos)))")
                    .font(wordFont)
                    .foregroundStyle(themeSpec.text)
                    .environment(\.layoutDirection, .rightToLeft)
            }
            if !meaning.isEmpty {
                Text("“\(meaning)”")
                    .font(BayaanFont.ui(size: 12.5, weight: .regular, language: language))
                    .foregroundStyle(themeSpec.textSecondary.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let irab {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(irab.entries.enumerated()), id: \.offset) { _, entry in
                        irabEntryRow(entry)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .rightToLeft)
            }
        }
    }

    @ViewBuilder
    private var focusedWordCard: some View {
        let focusedWord = activeWords.first { $0.position == currentPosition }
        let focusedIrab = activeIrabWords.first { $0.position == currentPosition }
        let wordGharib = activeGharibEntries.filter { e in
            guard let f = e.wordFrom else { return false }
            let t = e.wordTo ?? f
            return currentPosition >= f && currentPosition <= t
        }
        let wordRasm = RasmWordUnit.units(from: activeRasmNotes).first { unit in
            currentPosition >= unit.wordFrom && currentPosition <= unit.wordTo
        }
        // `gharib-v1.db` and `rasm-v1.db` are independent SQLite databases whose `sources.id`
        // both start at 1. Never combine them into `Dictionary(uniqueKeysWithValues:)`!
        let gharibSourcesById = store.gharibSourcesById

        let mushafText = MushafWordText.texts(of: focusedWord.map { [$0] } ?? [], source: store.dataSource).values.first
        let headerArabic: String = mushafText
            ?? focusedWord?.textUthmani
            ?? "الكلمة \(MushafMetadata.toEasternArabicDigits(Int(currentPosition)))"
        let headerSpans = (effectiveTajweed && focusedWord != nil)
            ? store.rustWordTajweedSpans(
                forText: headerArabic,
                verseKey: focusedWord?.verseKey ?? store.verseKey,
                wordPosition: focusedWord?.position ?? currentPosition,
                darkMode: themeSpec.isDark
            )
            : []
        let style = arabicStyle
        let annotatedHeader = style.attributedWord(
            headerArabic,
            isDivineName: !divineNamePositions(style, in: focusedWord.map { [$0] } ?? []).isEmpty,
            tajweedSpans: headerSpans,
            tajweedEnabled: effectiveTajweed,
            theme: themeSpec
        )
        let headerSize = style.size(.header)
        let aids = readingAids
        let trimmedTranslit = store.rewayah == .hafs && aids.wbwShowTransliteration
            ? (focusedWord?.transliteration.trimmingCharacters(in: .whitespaces) ?? "")
            : ""
        let trimmedGloss = aids.wbwShowTranslation
            ? (focusedWord?.translation.trimmingCharacters(in: .whitespaces) ?? "")
            : ""

        VStack(alignment: .leading, spacing: 14) {
            // 1. Header: Hafs chip (if non-Hafs), calligraphy word, gloss, Play pill & reference
            VStack(spacing: 6) {
                if store.rewayah != .hafs {
                    Text(tr("content:rewayah.short.hafs", en: "Hafs", ar: "حفص"))
                        .font(BayaanFont.ui(size: 11, weight: .semibold, language: language))
                        .foregroundStyle(themeSpec.text)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(themeSpec.text.opacity(0.08), in: Capsule())
                }

                Text(annotatedHeader)
                    .font(style.font(size: headerSize, isMushafText: mushafText != nil))
                    .studyArabicWeight(style.weight, size: headerSize)
                    .multilineTextAlignment(.center)
                    .environment(\.layoutDirection, .rightToLeft)

                if !trimmedTranslit.isEmpty || !trimmedGloss.isEmpty {
                    let parts = [
                        trimmedTranslit.isEmpty ? nil : trimmedTranslit,
                        trimmedGloss.isEmpty ? nil : "“\(trimmedGloss)”",
                    ].compactMap { $0 }
                    Text(parts.joined(separator: " · "))
                        .font(BayaanFont.ui(size: 13.5, weight: .regular, language: language))
                        .foregroundStyle(themeSpec.textSecondary)
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: 10) {
                    if let focusedWord {
                        playPill(for: focusedWord)
                    }

                    Text(
                        BayaanPlayerStudyL10n.tWith(
                            "sheets:wordView.wordRef",
                            params: [
                                TranslationParam(key: "verse", value: verseCaption),
                                TranslationParam(key: "n", value: ListeningFormatting.localizeDigits("\(currentPosition)", language: language)),
                            ],
                            engine: store.engine,
                            language: language,
                            en: "{{verse}} · word {{n}}",
                            ar: "{{verse}} · الكلمة {{n}}"
                        )
                    )
                    .font(BayaanFont.ui(size: 12, weight: .medium, language: language))
                    .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                }

                if store.rewayah != .hafs {
                    let shortRw = BayaanPlayerStudyL10n.shortRewayah(store.rewayah, engine: store.engine, language: language)
                    Text(
                        BayaanPlayerStudyL10n.tWith(
                            "sheets:wordView.hafsNoteReadings",
                            params: [TranslationParam(key: "rewayah", value: shortRw)],
                            engine: store.engine,
                            language: language,
                            en: "Meanings, audio, i'rab, morphology and rasm are for Hafs. Readings shows how {{rewayah}} reads it.",
                            ar: "المعاني والنطق والإعراب والصرف والرسم على رواية حفص، وتبيّن «القراءات» قراءة رواية {{rewayah}}."
                        )
                    )
                    .font(BayaanFont.ui(size: 11.5, weight: .regular, language: language))
                    .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity)

            // 2. Cross-Rewayah Readings Section (`WordReadingsSection.tsx`)
            Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)
            readingsSection

            // 3. Collapsible I'rab (الإعراب)
            if let focusedIrab, (!focusedIrab.entries.isEmpty || focusedIrab.agreed) {
                Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)
                DisclosureGroup(isExpanded: $irabExpanded) {
                    VStack(alignment: .leading, spacing: 8) {
                        // Two lines of a word can be the same text, so the index is the identity.
                        ForEach(Array(focusedIrab.entries.enumerated()), id: \.offset) { _, entry in
                            irabEntryRow(entry)
                        }
                        if focusedIrab.agreed {
                            HStack(spacing: 5) {
                                BayaanIconView(.check, size: 14, color: themeSpec.text.opacity(0.70))
                                Text(
                                    tr(
                                        "sheets:irab.agreed",
                                        en: "Confirmed by two independent analyses",
                                        ar: "متفق عليه في تحليلين مستقلين"
                                    )
                                )
                                .font(BayaanFont.ui(size: 11.5, weight: .medium, language: language))
                                .foregroundStyle(themeSpec.textSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
                    .environment(\.layoutDirection, .rightToLeft)
                } label: {
                    Text(tr("sheets:verseActions.irab", en: "I'rab", ar: "الإعراب"))
                        .font(BayaanFont.ui(size: 13.5, weight: .bold, language: language))
                        .foregroundStyle(themeSpec.text)
                }
                .tint(themeSpec.textSecondary)
            }

            // 4. Collapsible Morphology (الصرف) with Tappable Root Chip -> Root Search
            if let morph = focusedIrab?.morph, !morph.isEmpty {
                let rootFact = morph.first { $0.label.contains("جذر") || $0.label.localizedCaseInsensitiveContains("root") }
                let lemmaFact = morph.first { $0.label.contains("أصل") || $0.label.contains("مادة") || $0.label.localizedCaseInsensitiveContains("lemma") }
                let otherFacts = morph.filter { $0.id != rootFact?.id && $0.id != lemmaFact?.id }

                Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)
                DisclosureGroup(isExpanded: $morphExpanded) {
                    VStack(spacing: 8) {
                        if let rootFact {
                            HStack {
                                Text(rootFact.label)
                                    .font(BayaanFont.ui(size: 12.5, weight: .semibold, language: language))
                                    .foregroundStyle(themeSpec.textSecondary.opacity(0.80))
                                Spacer()
                                Button {
                                    store.openRootSearch(root: rootFact.value, initialLemma: lemmaFact?.value)
                                } label: {
                                    HStack(spacing: 5) {
                                        Text(rootFact.value)
                                            .font(BayaanFont.ui(size: 14, weight: .bold, language: .ar))
                                        Image(systemName: "magnifyingglass")
                                            .font(.system(size: 11, weight: .semibold))
                                    }
                                    .foregroundStyle(themeSpec.text)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(themeSpec.text.opacity(0.10), in: Capsule())
                                    .bayaanPointerHover(cornerRadius: 14)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("word_study_root_chip")
                            }
                        }

                        if let lemmaFact {
                            let resolvedLemma = linkedText(lemmaFact.value)
                            HStack {
                                Text(lemmaFact.label)
                                    .font(BayaanFont.ui(size: 12.5, weight: .semibold, language: language))
                                    .foregroundStyle(themeSpec.textSecondary.opacity(0.80))
                                Spacer()
                                Text(resolvedLemma)
                                    .font(BayaanFont.ui(size: 14, weight: .semibold, language: .ar))
                                    .foregroundStyle(themeSpec.text)
                                    .tint(themeSpec.accent)
                                    .environment(\.layoutDirection, .rightToLeft)
                            }
                        }

                        let visibleOthers = morphShowMore ? otherFacts : Array(otherFacts.prefix(rootFact == nil && lemmaFact == nil ? 2 : 0))
                        ForEach(visibleOthers) { fact in
                            let resolvedFactValue = linkedText(fact.value)
                            let isArabicValue = WordStudyTextFormatter.containsArabicScript(
                                String(resolvedFactValue.characters)
                            )
                            HStack {
                                Text(fact.label)
                                    .font(BayaanFont.ui(size: 12.5, weight: .semibold, language: language))
                                    .foregroundStyle(themeSpec.textSecondary.opacity(0.80))
                                Spacer()
                                Text(resolvedFactValue)
                                    .font(BayaanFont.ui(size: 13.5, weight: .semibold, language: isArabicValue ? .ar : language))
                                    .foregroundStyle(themeSpec.text)
                                    .tint(themeSpec.accent)
                                    .environment(\.layoutDirection, isArabicValue ? .rightToLeft : (language.isRTL ? .rightToLeft : .leftToRight))
                            }
                        }

                        let collapsedCount = rootFact == nil && lemmaFact == nil ? 2 : 0
                        if otherFacts.count > collapsedCount {
                            let extraDigits = ListeningFormatting.localizeDigits("\(otherFacts.count - collapsedCount)", language: language)
                            let toggleLabel = morphShowMore
                                ? tr("common:actions.showLess", en: "Show less", ar: "عرض أقل")
                                : "\(tr("common:actions.showMore", en: "Show more", ar: "عرض المزيد")) (+\(extraDigits))"
                            Button {
                                morphShowMore.toggle()
                            } label: {
                                Text(toggleLabel)
                                    .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                                    .foregroundStyle(themeSpec.text)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .bayaanPointerHover(cornerRadius: 6)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.top, 6)
                } label: {
                    Text(tr("sheets:irab.morphology", en: "Morphology (ṣarf)", ar: "الصرف"))
                        .font(BayaanFont.ui(size: 13.5, weight: .bold, language: language))
                        .foregroundStyle(themeSpec.text)
                }
                .tint(themeSpec.textSecondary)
            }

            // 5. Inline Gharib al-Quran (Arabic Meaning) for selected word
            if !wordGharib.isEmpty {
                let gharibTitle = tr("sheets:wordStudy.gharib.title", en: "Arabic meaning", ar: "معنى الكلمة")
                Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)
                VStack(alignment: .leading, spacing: 8) {
                    Text(language == .ar ? gharibTitle : gharibTitle.uppercased())
                        .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: language))
                        .tracking(BayaanTypographyRegistry.safeTracking(1.1, for: language))
                        .foregroundStyle(themeSpec.textSecondary.opacity(0.70))
                        .frame(maxWidth: .infinity, alignment: .leading)

                    ForEach(wordGharib) { entry in
                        let isLong = entry.gloss.count > 320
                        let isOpen = expandedGharibIds.contains(entry.id)
                        let shownGloss = (isLong && !isOpen)
                            ? String(entry.gloss.prefix(320)) + "…"
                            : entry.gloss

                        VStack(alignment: .leading, spacing: 5) {
                            // The mushaf's own words of a longer span; never the book's headword.
                            if let quote = GharibQuote.text(of: entry, in: activeWords) {
                                Text("«\(quote)»")
                                    .font(MushafFontLoader.shared.arabicReadingFont(size: 20, weight: .semibold))
                                    .foregroundStyle(themeSpec.text)
                            }
                            Text(shownGloss)
                                .font(BayaanFont.ui(size: CGFloat(14.5 * min(max(0.85, store.fontScale), 1.4)), weight: .regular, language: .ar))
                                .foregroundStyle(themeSpec.text)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if isLong {
                                Button(
                                    isOpen
                                        ? tr("common:actions.showLess", en: "Show less", ar: "عرض أقل")
                                        : tr("common:actions.showMore", en: "Show more", ar: "عرض المزيد")
                                ) {
                                    if isOpen { expandedGharibIds.remove(entry.id) } else { expandedGharibIds.insert(entry.id) }
                                }
                                .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                                .foregroundStyle(themeSpec.text)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .bayaanPointerHover(cornerRadius: 6)
                            }
                            if let src = gharibSourcesById[entry.sourceId] {
                                Text("\(src.nameAr) — \(src.authorAr)")
                                    .font(BayaanFont.ui(size: 11, weight: .regular, language: .ar))
                                    .foregroundStyle(themeSpec.textSecondary.opacity(0.72))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(themeSpec.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .environment(\.layoutDirection, .rightToLeft)
                    }

                    gharibPublisherLines(wordGharib, sources: gharibSourcesById)
                }
            }

            // 6. Inline Rasm al-Uthmani for selected word
            if let wordRasm {
                rasmSection(wordRasm)
            }
        }
        .padding(14)
        .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
        )
    }

    private func playPill(for word: WbwWord) -> some View {
        let phase = WordPronunciationPlayer.shared.state.phase(verseKey: word.verseKey, position: word.position)
        let label = WordPlayLabel(
            phase: phase,
            idleTitle: tr("common:actions.play", en: "Play", ar: "تشغيل"),
            idleIcon: "play.fill",
            engine: store.engine,
            language: language
        )
        return Button {
            if phase.isActive {
                WordPronunciationPlayer.shared.stop(engine: store.engine)
            } else {
                onPlayWordAudio(word)
            }
        } label: {
            label
                .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                .foregroundStyle(themeSpec.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(themeSpec.text.opacity(0.08), in: Capsule())
                .bayaanPointerHover(cornerRadius: 14)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("sheets:wordView.playWord", en: "Play the word", ar: "تشغيل الكلمة"))
        .accessibilityValue(label.title)
        .accessibilityIdentifier("word_study_play_word")
    }

    /// "Text from …" under the Arabic meanings (`GharibSection.tsx`).
    private func gharibPublisherLines(
        _ entries: [GharibEntryModel],
        sources: [UInt32: WordStudySourceModel]
    ) -> some View {
        let publishers = WordStudyCitation.publishers(of: entries, sources: sources, isRTL: language.isRTL)
        return ForEach(publishers, id: \.self) { publisher in
            let isolated = "\u{2068}\(publisher)\u{2069}"
            Text(
                BayaanPlayerStudyL10n.tWith(
                    "sheets:wordStudy.gharib.sources",
                    params: [TranslationParam(key: "source", value: isolated)],
                    engine: store.engine,
                    language: language,
                    en: "Text from \(isolated).",
                    ar: "النص من \(isolated)."
                )
            )
            .font(BayaanFont.ui(size: 11, weight: .regular, language: language))
            .foregroundStyle(themeSpec.textSecondary.opacity(0.72))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var readingsSection: some View {
        let verseKey = store.verseKey
        let position = currentPosition
        let rewayah = store.rewayah
        let rows = WordReadings.rows(loaded: store.rewayahReadings, source: store.dataSource, verseKey: verseKey)
        let slot = rows?.first { $0.position == position && !$0.groups.isEmpty }
        let notes = slot.map { WordReadings.notes(of: $0, in: rows ?? []) }
        let currentText: String? = rows.flatMap { rows in
            WordReadings.currentText(
                slot: slot,
                rows: rows,
                verseKey: verseKey,
                position: position,
                rewayah: rewayah,
                mushafWords: { store.dataSource?.getMushafWordSlots(verseKey: verseKey, rewayah: rewayah) ?? [] }
            )
        }
        return WordReadingsSectionView(
            slot: slot,
            currentRewayah: rewayah,
            themeSpec: themeSpec,
            engine: store.engine,
            notes: notes,
            currentText: currentText,
            isUnreadable: rows == nil,
            onRetry: { readingsAttempt += 1 }
        )
        // Try again reads the index once more.
        .id(readingsAttempt)
    }

    @ViewBuilder
    private func rasmSection(_ unit: RasmWordUnit) -> some View {
        let rasmTitle = tr("sheets:wordStudy.rasm.title", en: "Rasm", ar: "الرسم")
        let rasmSourcesList: [WordStudySourceModel] = store.rasmSources.isEmpty
            ? Array(store.rasmSourcesById.values)
            : store.rasmSources
        let rasmCitation = WordStudyTextFormatter.formatRasmSourceCitation(
            sources: rasmSourcesList,
            engine: store.engine,
            language: language
        )
        Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)
        VStack(alignment: .leading, spacing: 8) {
            Text(language == .ar ? rasmTitle : rasmTitle.uppercased())
                .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: language))
                .tracking(BayaanTypographyRegistry.safeTracking(1.1, for: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.70))
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                RasmUnitView(
                    unit: unit,
                    mushafText: unit.mushafText(in: activeWords),
                    arabicSize: 20,
                    language: language,
                    themeSpec: themeSpec,
                    engine: store.engine
                )
                if let rasmCitation {
                    Text(rasmCitation)
                        .font(BayaanFont.ui(size: 11, weight: .regular, language: language))
                        .foregroundStyle(themeSpec.textSecondary.opacity(0.72))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
                        .accessibilityIdentifier("word_study_rasm_source")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(themeSpec.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    // MARK: - Tab 2: 'books' (Classical I'rab Books, Lazily Loaded)

    /// The passages, grouped by the selected verses that they discuss.
    private var bookGroups: [IrabBookGroup] {
        let keys = store.hafsKeys
        if keys.count > 1, let dataSource = store.dataSource {
            return bookGroupsCache.groups(of: keys) { dataSource.getWordStudyBooksTab(verseKeys: [$0]).books }
        }
        let books = store.wordStudyBooksTab?.books ?? []
        return books.isEmpty ? [] : [IrabBookGroup(verseKeys: keys, books: books)]
    }

    @ViewBuilder
    private var booksTabContent: some View {
        let groups = bookGroups
        VStack(alignment: .leading, spacing: 12) {
            booksFootnote(
                tr(
                    "sheets:irab.booksNote",
                    en: "Each passage is the page of the book that discusses this verse, so it can also cover the verses around it.",
                    ar: "كل مقطع هو صفحة الكتاب التي تتناول هذه الآية، فقد تشمل الآيات المجاورة أيضًا."
                ),
                size: 11.5
            )
            if groups.isEmpty {
                EmptyStudyStateCard(
                    title: tr("sheets:irab.tabBooks", en: "I'rab books", ar: "كتب الإعراب"),
                    message: tr("sheets:irab.noBooks", en: "These books have no passage for this verse.", ar: "لا يوجد في هذه الكتب مقطع لهذه الآية."),
                    themeSpec: themeSpec
                )
            }
            ForEach(groups) { group in
                bookGroupSection(group)
            }
            booksFootnote(
                tr(
                    "sheets:irab.booksSources",
                    en: "Text from Quranpedia (quranpedia.net).",
                    ar: "النص من الموسوعة القرآنية (quranpedia.net)."
                ),
                size: 11
            )
        }
    }

    private func booksFootnote(_ text: String, size: CGFloat) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: size, weight: .regular, language: language))
            .foregroundStyle(themeSpec.textSecondary.opacity(0.8))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func bookGroupSection(_ group: IrabBookGroup) -> some View {
        if store.hafsKeys.count > 1 || store.rewayah != .hafs {
            // The passages are about Hafs verses, so never the rewayah's own `rangeLabel`.
            Text(localizedVerseRef(HafsVerseRange.label(of: group.verseKeys)))
                .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                .foregroundStyle(themeSpec.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        ForEach(group.books) { book in
            bookCard(book, groupId: group.id)
        }
    }

    private func bookCard(_ book: IrabBookPassagesModel, groupId: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(book.bookNameAr)
                    .font(BayaanFont.ui(size: 15, weight: .bold, language: .ar))
                    .foregroundStyle(themeSpec.text)
                if !book.authorAr.isEmpty {
                    Text(book.authorAr)
                        .font(BayaanFont.ui(size: 12, weight: .regular, language: .ar))
                        .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            ForEach(Array(book.passages.enumerated()), id: \.element.id) { idx, passage in
                if idx > 0 {
                    Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)
                }
                passageText(passage, key: "\(groupId):\(passage.id)")
                passageReference(passage)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
        )
        .environment(\.layoutDirection, .rightToLeft)
    }

    @ViewBuilder
    private func passageText(_ passage: IrabPassageModel, key: String) -> some View {
        let resolved = WordStudyTextFormatter.resolveWordRefPlaceholders(
            passage.text,
            verseKey: store.verseKey,
            verseWords: activeWords,
            engine: store.engine,
            language: language
        )
        let isOpen = expandedPassageKeys.contains(key)
        Text(IrabPassageCut.shown(resolved, open: isOpen))
            .font(BayaanFont.ui(size: CGFloat(15 * min(max(0.85, store.fontScale), 1.4)), weight: .regular, language: .ar))
            .lineSpacing(6)
            .foregroundStyle(themeSpec.text)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        if IrabPassageCut.isLong(resolved) {
            readMoreButton(isOpen: isOpen, key: key)
        }
    }

    private func readMoreButton(isOpen: Bool, key: String) -> some View {
        Button {
            if isOpen { expandedPassageKeys.remove(key) } else { expandedPassageKeys.insert(key) }
        } label: {
            Text(
                isOpen
                    ? tr("sheets:irab.readLess", en: "Show less", ar: "أقل")
                    : tr("sheets:irab.readMore", en: "Read more", ar: "المزيد")
            )
            .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
            .foregroundStyle(themeSpec.text)
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .bayaanPointerHover(cornerRadius: 6)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
    }

    @ViewBuilder
    private func passageReference(_ passage: IrabPassageModel) -> some View {
        if let part = passage.part, !part.isEmpty {
            let partDigits = ListeningFormatting.localizeDigits(part, language: language)
            if let page = passage.page, !page.isEmpty {
                let pageDigits = ListeningFormatting.localizeDigits(page, language: language)
                Text(
                    BayaanPlayerStudyL10n.tWith(
                        "sheets:irab.passageRef",
                        params: [
                            TranslationParam(key: "part", value: partDigits),
                            TranslationParam(key: "page", value: pageDigits),
                        ],
                        engine: store.engine,
                        language: language,
                        en: "Vol. {{part}}, p. {{page}}",
                        ar: "الجزء {{part}}، الصفحة {{page}}"
                    )
                )
                .font(BayaanFont.ui(size: 11, weight: .regular, language: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.65))
            } else {
                Text("ج \(partDigits)")
                    .font(BayaanFont.ui(size: 11, weight: .regular, language: .ar))
                    .foregroundStyle(themeSpec.textSecondary.opacity(0.65))
            }
        }
    }

    // MARK: - Fixed RTL Word Stepper Bar (`WordStudyContent.tsx:616-638`)

    /// Physical LEFT = Next Word (`←`), Physical RIGHT = Prev Word (`→`), matching Quran RTL order in BOTH locales!
    private var rtlWordStepperFooter: some View {
        // Over every selected verse.
        let step = store.wordStepPosition
        let canPrev = step.canPrevious
        let canNext = step.canNext
        let wordOfText = BayaanPlayerStudyL10n.tWith(
            "sheets:irab.wordOf",
            params: [
                TranslationParam(key: "n", value: ListeningFormatting.localizeDigits("\(step.number)", language: language)),
                TranslationParam(key: "total", value: ListeningFormatting.localizeDigits("\(step.total)", language: language)),
            ],
            engine: store.engine,
            language: language,
            en: "Word {{n}} of {{total}}",
            ar: "الكلمة {{n}} من {{total}}"
        )

        return VStack(spacing: 0) {
            Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)
            HStack {
                Button {
                    if let nextWord = store.stepWord(delta: 1) {
                        let after = store.wordStepPosition
                        announceWordStep(nextWord, index: after.number, total: after.total)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(tr("sheets:wordView.next", en: "Next", ar: "التالية"))
                            .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                    }
                    .foregroundStyle(canNext ? themeSpec.text : themeSpec.textSecondary.opacity(0.35))
                    .padding(.vertical, 8)
                    .padding(.horizontal, 10)
                    .bayaanPointerHover(cornerRadius: 8)
                }
                .buttonStyle(.plain)
                .disabled(!canNext)
                .accessibilityLabel(tr("sheets:wordView.nextWord", en: "Next word", ar: "الكلمة التالية"))
                .accessibilityIdentifier("word_study_next_word")

                Spacer()

                Text(wordOfText)
                    .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                    .foregroundStyle(themeSpec.textSecondary)

                Spacer()

                Button {
                    if let prevWord = store.stepWord(delta: -1) {
                        let after = store.wordStepPosition
                        announceWordStep(prevWord, index: after.number, total: after.total)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(tr("sheets:wordView.previous", en: "Previous", ar: "السابقة"))
                            .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(canPrev ? themeSpec.text : themeSpec.textSecondary.opacity(0.35))
                    .padding(.vertical, 8)
                    .padding(.horizontal, 10)
                    .bayaanPointerHover(cornerRadius: 8)
                }
                .buttonStyle(.plain)
                .disabled(!canPrev)
                .accessibilityLabel(tr("sheets:wordView.previousWord", en: "Previous word", ar: "الكلمة السابقة"))
                .accessibilityIdentifier("word_study_prev_word")
            }
            .environment(\.layoutDirection, .leftToRight)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(themeSpec.background)
        }
    }

    private func irabEntryRow(_ entry: IrabEntryModel) -> some View {
        let resolvedText = linkedText(entry.text)
        return VStack(alignment: .leading, spacing: 3) {
            if !entry.label.isEmpty {
                Text(entry.label)
                    .font(BayaanFont.ui(size: 11.5, weight: .bold, language: .ar))
                    .foregroundStyle(themeSpec.text)
            }
            Text(resolvedText)
                .font(BayaanFont.ui(size: CGFloat(15 * min(max(0.85, store.fontScale), 1.4)), weight: .regular, language: .ar))
                .foregroundStyle(themeSpec.text)
                .tint(themeSpec.accent)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func announceWordStep(_ word: WbwWord, index: Int, total: Int) {
        #if os(iOS)
        let message = BayaanPlayerStudyL10n.tWith(
            "sheets:wordView.announce",
            params: [
                TranslationParam(key: "word", value: word.textUthmani),
                TranslationParam(key: "n", value: ListeningFormatting.localizeDigits("\(index)", language: language)),
                TranslationParam(key: "total", value: ListeningFormatting.localizeDigits("\(total)", language: language)),
            ],
            engine: store.engine,
            language: language,
            en: "{{word}}, word {{n}} of {{total}}",
            ar: "{{word}}، الكلمة {{n}} من {{total}}"
        )
        UIAccessibility.post(
            notification: .announcement,
            argument: message
        )
        #endif
    }
}

// MARK: - 8-Rewayah Cross-Rewayah Word Readings Section (`WordReadingsSection.tsx`)

public struct WordReadingsSectionView: View {
    @Environment(\.bayaanLanguage) private var language

    /// The word's row of the readings index; `nil` for a word that every rewayah reads alike.
    public let slot: WordReadingSlotModel?
    public let currentRewayah: RewayahId
    public let themeSpec: MushafReadingThemeSpec
    public let engine: (any BayaanEngineProtocol)?
    private let notes: WordReadings.Notes?
    /// How the current rewayah's mushaf writes the word, when the groups do not show it.
    private let currentText: String?
    private let isUnreadable: Bool
    private let onRetry: () -> Void

    public init(
        slot: WordReadingSlotModel?,
        currentRewayah: RewayahId,
        themeSpec: MushafReadingThemeSpec,
        engine: (any BayaanEngineProtocol)? = nil
    ) {
        self.init(slot: slot, currentRewayah: currentRewayah, themeSpec: themeSpec, engine: engine, notes: nil)
    }

    init(
        slot: WordReadingSlotModel?,
        currentRewayah: RewayahId,
        themeSpec: MushafReadingThemeSpec,
        engine: (any BayaanEngineProtocol)?,
        notes: WordReadings.Notes?,
        currentText: String? = nil,
        isUnreadable: Bool = false,
        onRetry: @escaping () -> Void = {}
    ) {
        self.slot = slot
        self.currentRewayah = currentRewayah
        self.themeSpec = themeSpec
        self.engine = engine
        self.notes = notes
        self.currentText = currentText
        self.isUnreadable = isUnreadable
        self.onRetry = onRetry
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    private var summaryText: String {
        if (slot?.groups.count ?? 0) > 1 {
            return tr(
                "sheets:wordReadings.differs",
                en: "Read differently across the rewayat",
                ar: "تختلف قراءتها بين الروايات"
            )
        }
        let silahRewayat = slot?.memberOverrides.filter { !$0.silahIndices.isEmpty }.map(\.rewayah) ?? []
        if !silahRewayat.isEmpty {
            let names = rewayahNames(silahRewayat)
            return BayaanPlayerStudyL10n.tWith(
                "sheets:wordReadings.alikeWithSilah",
                params: [TranslationParam(key: "names", value: names)],
                engine: engine,
                language: language,
                en: "Read the same way in all 8 rewayat; silah in {{names}}",
                ar: "تُقرأ بوجه واحد في الروايات الثماني، مع الصلة عند {{names}}"
            )
        }
        return tr(
            "sheets:wordReadings.alike",
            en: "Read the same way in all 8 rewayat",
            ar: "تُقرأ بوجه واحد في الروايات الثماني"
        )
    }

    private func shortName(_ rewayah: RewayahId) -> String {
        BayaanPlayerStudyL10n.shortRewayah(rewayah, engine: engine, language: language)
    }

    private func rewayahNames(_ rewayat: [RewayahId]) -> String {
        rewayat
            .map { shortName($0) }
            .joined(separator: tr("sheets:wordReadings.listSeparator", en: ", ", ar: "، "))
    }

    private func namesLine(_ key: String, _ rewayat: [RewayahId], en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.tWith(
            key,
            params: [TranslationParam(key: "names", value: rewayahNames(rewayat))],
            engine: engine,
            language: language,
            en: en,
            ar: ar
        )
    }

    private func verseEndLine(_ end: WordReadings.VerseEnd) -> String {
        BayaanPlayerStudyL10n.tWith(
            "sheets:wordReadings.verseEndHere",
            params: [
                TranslationParam(key: "verse", value: ListeningFormatting.localizeDigits("\(end.verse)", language: language)),
                TranslationParam(key: "names", value: rewayahNames(end.rewayat)),
            ],
            engine: engine,
            language: language,
            en: "Verse {{verse}} ends after this word in {{names}}",
            ar: "تنتهي الآية {{verse}} بعد هذه الكلمة عند {{names}}"
        )
    }

    /// What the readings alone do not say, in the order of `WordReadingsSection.tsx`.
    private var noteLines: [String] {
        guard let notes else { return [] }
        var lines: [String] = []
        if !notes.joined.isEmpty {
            lines.append(namesLine(
                "sheets:wordReadings.writtenJoined", notes.joined,
                en: "Written as one word in {{names}}", ar: "تُكتب كلمةً واحدة عند {{names}}"
            ))
        }
        if !notes.apart.isEmpty {
            lines.append(namesLine(
                "sheets:wordReadings.writtenApart", notes.apart,
                en: "Written as two words in {{names}}", ar: "تُكتب كلمتين عند {{names}}"
            ))
        }
        lines += notes.verseEnds.map { verseEndLine($0) }
        if !notes.noVerseEnd.isEmpty {
            lines.append(namesLine(
                "sheets:wordReadings.noVerseEndHere", notes.noVerseEnd,
                en: "No verse ends after this word in {{names}}", ar: "لا تنتهي آيةٌ بعد هذه الكلمة عند {{names}}"
            ))
        }
        if !notes.basmalaUnnumbered.isEmpty {
            lines.append(namesLine(
                "sheets:wordReadings.basmalaUnnumbered", notes.basmalaUnnumbered,
                en: "Bismillah is not counted as a verse of al-Fatiha in {{names}}",
                ar: "لا تُعدّ البسملة آيةً من الفاتحة عند {{names}}"
            ))
        }
        return lines
    }

    private var spanLine: String? {
        switch notes?.span {
        case .next:
            return tr("sheets:wordReadings.readTogetherNext", en: "Read together with the next word", ar: "تُقرأ مع الكلمة التي بعدها")
        case .previous:
            return tr("sheets:wordReadings.readTogetherPrevious", en: "Read together with the previous word", ar: "تُقرأ مع الكلمة التي قبلها")
        case nil:
            return nil
        }
    }

    /// The renderer chosen in the Mushaf settings.
    private var savedRenderer: MushafRenderer {
        guard let settings = try? engine?.getAppSettings() else { return .dkV2 }
        return MushafRenderer.from(script: settings.mushafScript)
    }

    /// A reading in the mushaf font of its rewayah, with the silah marks in the mushaf's silah colour
    /// (`ReadingText.tsx`). The Uthmani font lacks marks that these texts use.
    private func readingText(_ line: MemberReadingLine, renderer: MushafRenderer, size: CGFloat) -> some View {
        var text = AttributedString()
        for run in line.runs {
            var piece = AttributedString(run.text)
            piece.foregroundColor = run.marked ? TajweedRule.silahColor : themeSpec.text
            text.append(piece)
        }
        return Text(text)
            .font(MushafFontLoader.shared.digitalKhattReadingFont(for: renderer, rewayah: line.rewayah, size: size))
            .multilineTextAlignment(.leading)
    }

    /// A member's own spelling, smaller than the group's text.
    private func memberLine(_ line: MemberReadingLine, renderer: MushafRenderer) -> some View {
        let name = BayaanPlayerStudyL10n.shortRewayah(line.rewayah, engine: engine, language: language)
        let label = BayaanPlayerStudyL10n.tWith(
            "sheets:wordReadings.memberA11y",
            params: [
                TranslationParam(key: "name", value: name),
                TranslationParam(key: "text", value: line.text),
            ],
            engine: engine,
            language: language,
            en: "{{name}}: {{text}}",
            ar: "{{name}}: {{text}}"
        )
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(name)
                .font(BayaanFont.ui(size: 11.5, weight: .medium, language: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
            readingText(line, renderer: renderer, size: 19)
                .environment(\.layoutDirection, .rightToLeft)
        }
        .padding(.top, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    public var body: some View {
        let titleText = tr("sheets:wordReadings.title", en: "Readings", ar: "القراءات")

        VStack(alignment: .leading, spacing: 8) {
            Text(language == .ar ? titleText : titleText.uppercased())
                .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: language))
                .tracking(BayaanTypographyRegistry.safeTracking(1.1, for: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.70))

            if isUnreadable {
                loadFailedContent
            } else {
                readingsContent
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var loadFailedContent: some View {
        smallText(tr("sheets:wordReadings.loadFailed", en: "Couldn't load the readings.", ar: "تعذّر تحميل القراءات."))
        Button(action: onRetry) {
            Text(tr("common:actions.tryAgain", en: "Try again", ar: "حاول مجددًا"))
                .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                .foregroundStyle(themeSpec.text)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .bayaanPointerHover(cornerRadius: 8)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var readingsContent: some View {
        let renderer = savedRenderer

        Text(summaryText)
            .font(BayaanFont.ui(size: 12, weight: .regular, language: language))
            .foregroundStyle(themeSpec.textSecondary.opacity(0.85))
        if let spanLine {
            smallText(spanLine)
        }
        if let slot {
            groupCard(slot, renderer: renderer)
        } else if let currentText {
            currentRewayahCard(currentText, renderer: renderer)
        }
        ForEach(noteLines, id: \.self) { line in
            smallText(line)
        }
        smallText(
            tr(
                "sheets:wordReadings.scope",
                en: "Covers 8 rewayat from 4 of the 10 readers. Most differences in pronunciation rules, such as madd length and tashil, are not listed.",
                ar: "تشمل ثماني روايات لأربعة من القرّاء العشرة. ولا يُذكر أكثر الفروق في أحكام الأداء كمقادير المد والتسهيل."
            )
        )
        smallText(
            tr(
                "sheets:wordReadings.source",
                en: "Text of each rewayah from the KFGQPC riwayah editions.",
                ar: "نص كل رواية من إصدارات مجمع الملك فهد لطباعة المصحف الشريف."
            )
        )
    }

    private func smallText(_ text: String) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: 11, weight: .regular, language: language))
            .foregroundStyle(themeSpec.textSecondary.opacity(0.72))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The current rewayah's own spelling of a word that has no row.
    private func currentRewayahCard(_ text: String, renderer: MushafRenderer) -> some View {
        let name = shortName(currentRewayah)
        let label = BayaanPlayerStudyL10n.tWith(
            "sheets:wordReadings.groupA11yCurrent",
            params: [
                TranslationParam(key: "text", value: text),
                TranslationParam(key: "narrators", value: name),
            ],
            engine: engine,
            language: language,
            en: "{{text}}, read by {{narrators}}, including the current rewayah",
            ar: "{{text}}، بقراءة {{narrators}}، ومنها الرواية الحالية"
        )
        let currentTag = tr("sheets:wordReadings.current", en: "Current", ar: "الحالية")
        return VStack(alignment: .leading, spacing: 4) {
            readingText(MemberReadingLine(rewayah: currentRewayah, text: text), renderer: renderer, size: 24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .rightToLeft)
            Text("\(name) (\(currentTag))")
                .font(BayaanFont.ui(size: 11.5, weight: .semibold, language: language))
                .foregroundStyle(themeSpec.text)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(themeSpec.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private func groupCard(_ slot: WordReadingSlotModel, renderer: MushafRenderer) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(slot.groups.enumerated()), id: \.offset) { idx, group in
                if idx > 0 {
                    Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)
                }
                groupRow(group, in: slot, renderer: renderer)
            }
        }
        .background(themeSpec.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func groupRow(_ group: WordReadingGroupModel, in slot: WordReadingSlotModel, renderer: MushafRenderer) -> some View {
        let currentTag = tr("sheets:wordReadings.current", en: "Current", ar: "الحالية")
        let notReadLabel = tr("sheets:wordReadings.notRead", en: "Not read", ar: "لا تُقرأ")
        let clusterSep = tr("sheets:wordReadings.clusterSeparator", en: " · ", ar: " · ")
        let isDiff = group.kind == .differs
        let includesCurrent = group.members.contains(currentRewayah)
        let memberLabels = group.members
            .map { rew in rew == currentRewayah ? "\(shortName(rew)) (\(currentTag))" : shortName(rew) }
            .joined(separator: clusterSep)
        let ownLines = MemberReadingLine.lines(of: group, in: slot, current: currentRewayah, mushafText: currentText)

        return HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(
                    isDiff
                        ? TajweedRule.rewayahDiffBackground.opacity(2.6)
                        : (includesCurrent ? themeSpec.text : themeSpec.textSecondary.opacity(0.25))
                )
                .frame(width: 3)

            VStack(alignment: .leading, spacing: 4) {
                if group.kind == .omitted {
                    Text(notReadLabel)
                        .font(BayaanFont.ui(size: 13, weight: .medium, language: language))
                        .italic()
                        .foregroundStyle(themeSpec.textSecondary)
                } else {
                    readingText(MemberReadingLine.groupLine(of: group, in: slot), renderer: renderer, size: 24)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, .rightToLeft)
                }

                Text(memberLabels)
                    .font(BayaanFont.ui(size: 11.5, weight: includesCurrent ? .semibold : .regular, language: language))
                    .foregroundStyle(includesCurrent ? themeSpec.text : themeSpec.textSecondary.opacity(0.75))

                ForEach(ownLines, id: \.rewayah) { line in
                    memberLine(line, renderer: renderer)
                }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .bayaanPointerHover(cornerRadius: 8)
    }
}

// MARK: - Source-Compatible Standalone `IrabStudyView`

public struct IrabStudyView: View {
    public let verseKey: VerseKey
    public let rewayah: RewayahId
    public let words: [WbwWord]
    public let wordStudy: WordStudyBundleModel?
    public let language: LanguageCode
    public let tajweedEnabled: Bool
    public let fontScale: Float
    public let themeSpec: MushafReadingThemeSpec
    public let initialWordPosition: UInt16?
    public let engine: (any BayaanEngineProtocol)?
    public let onPlayWordAudio: (WbwWord) -> Void
    public let onOpenGharibTab: (() -> Void)?
    public let onOpenRasmTab: (() -> Void)?

    @State private var subTab: WordStudyInternalTab = .words
    @State private var selectedPosition: UInt16

    public init(
        verseKey: VerseKey,
        rewayah: RewayahId,
        words: [WbwWord],
        wordStudy: WordStudyBundleModel?,
        language: LanguageCode,
        tajweedEnabled: Bool,
        fontScale: Float,
        themeSpec: MushafReadingThemeSpec,
        initialWordPosition: UInt16? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        onPlayWordAudio: @escaping (WbwWord) -> Void,
        onOpenGharibTab: (() -> Void)? = nil,
        onOpenRasmTab: (() -> Void)? = nil
    ) {
        self.verseKey = verseKey
        self.rewayah = rewayah
        self.words = words
        self.wordStudy = wordStudy
        self.language = language
        self.tajweedEnabled = tajweedEnabled
        self.fontScale = fontScale
        self.themeSpec = themeSpec
        self.initialWordPosition = initialWordPosition
        self.engine = engine
        self.onPlayWordAudio = onPlayWordAudio
        self.onOpenGharibTab = onOpenGharibTab
        self.onOpenRasmTab = onOpenRasmTab
        self._selectedPosition = State(initialValue: initialWordPosition ?? words.first?.position ?? 1)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                ForEach(WordStudyInternalTab.allCases) { tab in
                    let active = subTab == tab
                    Button {
                        subTab = tab
                    } label: {
                        Text(tab.localizedTitle(engine: engine, language: language))
                            .font(BayaanFont.ui(size: 12.5, weight: .semibold, language: language))
                            .foregroundStyle(active ? themeSpec.text : themeSpec.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(active ? themeSpec.text.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .bayaanPointerHover(cornerRadius: 9)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if subTab == .books {
                let passages = wordStudy?.irabPassages ?? []
                if passages.isEmpty {
                    EmptyStudyStateCard(
                        title: BayaanPlayerStudyL10n.t("sheets:irab.tabBooks", engine: engine, language: language, en: "I'rab books", ar: "كتب الإعراب"),
                        message: BayaanPlayerStudyL10n.t("sheets:irab.noBooks", engine: engine, language: language, en: "These books have no passage for this verse.", ar: "لا يوجد في هذه الكتب مقطع لهذه الآية."),
                        themeSpec: themeSpec
                    )
                } else {
                    ForEach(passages) { passage in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(passage.bookNameAr)
                                .font(BayaanFont.ui(size: 14, weight: .bold, language: .ar))
                                .foregroundStyle(themeSpec.text)
                            let resolvedPassage = WordStudyTextFormatter.resolveWordRefPlaceholders(
                                passage.text,
                                verseKey: verseKey,
                                verseWords: words,
                                engine: engine,
                                language: language
                            )
                            Text(resolvedPassage)
                                .font(BayaanFont.ui(size: 15, weight: .regular, language: .ar))
                                .foregroundStyle(themeSpec.text)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(passage.authorAr)
                                .font(BayaanFont.ui(size: 11.5, weight: .regular, language: .ar))
                                .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                        )
                        .environment(\.layoutDirection, .rightToLeft)
                    }
                }
            } else {
                HafsWordGridView(
                    words: words,
                    selectedWordPosition: selectedPosition,
                    themeSpec: themeSpec,
                    language: language,
                    tajweedEnabled: tajweedEnabled && rewayah == .hafs,
                    fontScale: fontScale,
                    onWordPress: { tapped in
                        selectedPosition = tapped.position
                        onPlayWordAudio(tapped)
                    }
                )
            }
        }
    }
}
