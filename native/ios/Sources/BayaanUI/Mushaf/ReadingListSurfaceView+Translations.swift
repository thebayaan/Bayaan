import BayaanCoreModels
import SwiftUI

extension ReadingListSurfaceView {
    // MARK: - Translations

    /// The notes of a row's divided Hafs verses, placed as RN `UnitRowTranslations` places them, verse by
    /// verse: a verse translated under an earlier row leads the row, so its note goes above the row's own
    /// translations (Warsh 11:82 ends Hafs 11:82 and holds 11:83); any other note goes below them.
    nonisolated static func sharedNotes(
        _ shared: [SharedHafsVerse],
        ownedKeys: [VerseKey]
    ) -> (above: [SharedHafsVerse], below: [SharedHafsVerse]) {
        let above = shared.filter { !ownedKeys.contains($0.hafsKey) }
        let below = shared.filter { ownedKeys.contains($0.hafsKey) }
        return (above, below)
    }

    /// The translations of the Hafs verses the row owns, with a note for each Hafs verse the rewayah
    /// divides.
    @ViewBuilder
    func translationStack(of row: VerseByVerseRowItem, ownedKeys: [VerseKey]) -> some View {
        let isEmpty = row.translations.isEmpty && row.sharedTranslations.isEmpty
        if store.showTranslationsInVerseMode && !isEmpty {
            let notes = Self.sharedNotes(row.sharedTranslations, ownedKeys: ownedKeys)
            VStack(alignment: .leading, spacing: BayaanScale.vs(6)) {
                sharedTranslationNotes(notes.above)
                ForEach(row.translations) { trans in
                    translationEntry(trans, of: row, ownedKeys: ownedKeys)
                }
                sharedTranslationNotes(notes.below)
            }
            .padding(.top, BayaanScale.vs(8))
        }
    }

    private func sharedTranslationNotes(_ verses: [SharedHafsVerse]) -> some View {
        ForEach(verses, id: \.self) { verse in
            sharedTranslationNote(verse)
        }
    }

    private func sharedTranslationNote(_ verse: SharedHafsVerse) -> some View {
        Text(store.sharedTranslationNote(verse))
            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: activeLanguage))
            .foregroundStyle(store.themeSpec.text.opacity(0.60))
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
    }

    /// `VerseItem.tsx:861-910`, `FormattedText.tsx`: 18pt Manrope-Regular with inline clickable blue
    /// `#3498db` `[1]`,`[2]` footnote superscripts, zero extra iOS lineSpacing (`FormattedText.tsx:163`),
    /// and upright Manrope-Regular attribution below.
    @ViewBuilder
    private func translationEntry(
        _ trans: VerseTranslationModel,
        of row: VerseByVerseRowItem,
        ownedKeys: [VerseKey]
    ) -> some View {
        let theme = store.themeSpec
        let translationSize = BayaanScale.ms(store.translationFontSizePt)
        let isRtl = trans.direction == .rtl
        let resolved = resolvedTranslationContent(for: trans, keys: ownedKeys)

        VStack(alignment: isRtl ? .trailing : .leading, spacing: 0) {
            #if os(iOS)
            ReadingTranslationLabelView(
                html: resolved.html,
                baseFontSize: translationSize,
                textColor: theme.text,
                isRtl: isRtl,
                onTapFootnote: { url in
                    handleFootnoteURL(url, row: row, trans: trans, resolvedFootnotes: resolved.footnotes)
                },
                onTapBackground: {
                    store.toggleImmersive()
                },
                onLongPressRow: {
                    longPressVerse(row)
                }
            )
            .frame(maxWidth: .infinity, alignment: isRtl ? .trailing : .leading)
            #else
            let attributed = Self.buildFormattedTranslation(
                html: resolved.html,
                baseFontSize: translationSize,
                textColor: theme.text,
                rowId: row.id,
                editionId: trans.editionId
            )
            Text(attributed)
                .multilineTextAlignment(isRtl ? .trailing : .leading)
                .frame(maxWidth: .infinity, alignment: isRtl ? .trailing : .leading)
                .environment(\.layoutDirection, isRtl ? .rightToLeft : .leftToRight)
                .environment(\.openURL, OpenURLAction { url in
                    handleFootnoteURL(url, row: row, trans: trans, resolvedFootnotes: resolved.footnotes)
                    return .handled
                })
            #endif

            Text(trans.editionName)
                .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: isRtl ? .ar : .en))
                .foregroundStyle(theme.text.opacity(0.60))
                .frame(maxWidth: .infinity, alignment: isRtl ? .trailing : .leading)
                .padding(.top, BayaanScale.vs(2))
                .padding(.bottom, BayaanScale.vs(4))

            if let open = expandedFootnote,
               open.rowId == row.id,
               open.editionId == trans.editionId {
                footnoteCard(open, theme: theme, isTranslationRTL: isRtl)
            }
        }
    }

    /// The source marks letters with `<u>` and `<b>`, so it is drawn as a translation is (RN `VerseItem.tsx`).
    @ViewBuilder
    func transliterationText(of row: VerseByVerseRowItem) -> some View {
        let theme = store.themeSpec
        let size = BayaanScale.ms(store.transliterationFontSizePt)
        #if os(iOS)
        ReadingTranslationLabelView(
            html: row.transliteration,
            baseFontSize: size,
            textColor: theme.text,
            isRtl: false,
            onTapFootnote: { _ in },
            onTapBackground: {
                store.toggleImmersive()
            },
            onLongPressRow: {
                longPressVerse(row)
            }
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, BayaanScale.vs(8))
        #else
        Text(Self.buildFormattedTranslation(
            html: row.transliteration,
            baseFontSize: size,
            textColor: theme.text,
            rowId: row.id,
            editionId: "transliteration"
        ))
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, .leftToRight)
        .padding(.top, BayaanScale.vs(8))
        #endif
    }

    // MARK: - Formatted Translation & Interactive Footnotes (`FormattedText.tsx` 1:1)

    /// Resolves raw HTML translation markup carrying `<sup foot_note="ID">N</sup>` tags and its footnote bodies.
    /// Uses `trans.text` directly whenever it already carries `<sup>` tags; otherwise, for bundled Saheeh International,
    /// hydrates exact `<sup foot_note="ID">N</sup>` markup and footnote map from `PlayerBundledTranslationLookup`.
    private func resolvedTranslationContent(
        for trans: VerseTranslationModel,
        keys: [VerseKey]
    ) -> (html: String, footnotes: [String: String]) {
        if trans.text.localizedCaseInsensitiveContains("<sup") {
            return (trans.text, trans.footnotes)
        }
        let isSaheeh = trans.editionId == "20"
            || trans.editionId.lowercased() == "en.sahih"
            || trans.editionId.lowercased().contains("saheeh")
            || trans.editionName.localizedCaseInsensitiveContains("saheeh")
            || trans.editionName.localizedCaseInsensitiveContains("sahih")
        // Until the footnotes are loaded the plain text stands; reading the state draws the row again then.
        if isSaheeh, bundledTranslationReady {
            if let bundled = PlayerBundledTranslationLookup.shared.lookupCombined(
                verseKeys: keys,
                fallbackPlainText: { trans.text }
            ), !bundled.rawHtml.isEmpty {
                var merged = trans.footnotes
                for (k, v) in bundled.footnotes where merged[k] == nil {
                    merged[k] = v
                }
                return (bundled.rawHtml, merged)
            }
        }
        return (trans.text, trans.footnotes)
    }

    private func handleFootnoteURL(
        _ url: URL,
        row: VerseByVerseRowItem,
        trans: VerseTranslationModel,
        resolvedFootnotes: [String: String]
    ) {
        guard url.scheme == "bayaan-footnote" else { return }
        let comps = url.pathComponents.filter { $0 != "/" }
        guard comps.count >= 2 else { return }
        let fnId = comps[0]
        let fnNum = comps[1]
        if let current = expandedFootnote,
           current.rowId == row.id,
           current.editionId == trans.editionId,
           current.footnoteId == fnId {
            expandedFootnote = nil
            return
        }
        let footnoteWord = t("player:verse.footnote", fallbackEn: "Footnote", fallbackAr: "حاشية")
        let body = resolvedFootnotes[fnId]
            ?? resolvedFootnotes[fnNum]
            ?? trans.footnotes[fnId]
            ?? trans.footnotes[fnNum]
            ?? "\(footnoteWord) [\(localizedDigits(fnNum))]"
        expandedFootnote = ExpandedFootnote(
            rowId: row.id,
            editionId: trans.editionId,
            footnoteId: fnId,
            number: fnNum,
            text: VerseClipboardFormatter.stripHtmlTags(body)
        )
    }

    @ViewBuilder
    private func footnoteCard(
        _ fn: ExpandedFootnote,
        theme: MushafReadingThemeSpec,
        isTranslationRTL: Bool
    ) -> some View {
        let footnoteWord = t("player:verse.footnote", fallbackEn: "Footnote", fallbackAr: "حاشية")
        let closeLabel = t("common:actions.close", fallbackEn: "Close", fallbackAr: "إغلاق")
        VStack(alignment: .leading, spacing: BayaanScale.vs(6)) {
            HStack {
                Text("\(footnoteWord) \(localizedDigits(fn.number))")
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .bold, language: activeLanguage))
                    .foregroundStyle(theme.text)
                Spacer()
                Button {
                    expandedFootnote = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.textSecondary)
                        .padding(4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(closeLabel)
            }
            .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)

            Text(fn.text)
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: isTranslationRTL ? .ar : .en))
                .foregroundStyle(theme.text.opacity(0.9))
                .lineSpacing(4)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, isTranslationRTL ? .rightToLeft : .leftToRight)
        }
        .padding(BayaanScale.ms(12))
        .background(
            theme.text.opacity(0.08),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
        )
        .padding(.top, BayaanScale.vs(6))
    }

    /// Parses `<b>`, `<i>`, `<u>`, and `<sup foot_note="ID">N</sup>` HTML tags matching
    /// `origin/develop/components/utils/FormattedText.tsx`, rendering clickable `#3498db` bold `[N]` markers.
    private static func buildFormattedTranslation(
        html: String,
        baseFontSize: CGFloat,
        textColor: Color,
        rowId: String,
        editionId: String
    ) -> AttributedString {
        let cleaned = decodeBasicEntities(html)
        let pattern = #"(<\/?(?:b|i|u|sup)(?:\s+[^>]*)?\/?>)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            var fallback = AttributedString(VerseClipboardFormatter.stripHtmlTags(cleaned))
            fallback.font = BayaanFont.ui(size: baseFontSize, weight: .regular)
            fallback.foregroundColor = textColor
            return fallback
        }

        let ns = cleaned as NSString
        let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))
        var tokens: [String] = []
        var cursor = 0
        for m in matches {
            if m.range.location > cursor {
                tokens.append(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))
            }
            tokens.append(ns.substring(with: m.range))
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length {
            tokens.append(ns.substring(from: cursor))
        }

        var result = AttributedString()
        var isBold = false
        var isItalic = false
        var isUnderline = false
        var inFootnote = false
        var currentFootnoteId = ""
        var currentFootnoteNum = ""
        let footnoteBlue = Color(bayaanHex: "#3498db")
        let supSize = max(baseFontSize * 0.75, 10)

        for token in tokens {
            let lower = token.lowercased()
            if lower.hasPrefix("<sup") && lower.contains("foot_note") {
                inFootnote = true
                currentFootnoteNum = ""
                if let range = token.range(of: #"foot_note\s*=\s*["']([^"']+)["']"#, options: .regularExpression) {
                    let attr = String(token[range])
                    if let firstQuote = attr.firstIndex(where: { $0 == "\"" || $0 == "'" }),
                       let lastQuote = attr.lastIndex(where: { $0 == "\"" || $0 == "'" }),
                       firstQuote < lastQuote {
                        currentFootnoteId = String(attr[attr.index(after: firstQuote)..<lastQuote])
                    } else {
                        currentFootnoteId = ""
                    }
                } else {
                    currentFootnoteId = ""
                }
                continue
            }

            switch lower {
            case "<b>":
                isBold = true
            case "</b>":
                isBold = false
            case "<i>":
                isItalic = true
            case "</i>":
                isItalic = false
            case "<u>":
                isUnderline = true
            case "</u>":
                isUnderline = false
            case "<sup>":
                inFootnote = true
                currentFootnoteId = ""
                currentFootnoteNum = ""
            case "</sup>":
                if inFootnote, !currentFootnoteNum.isEmpty {
                    let label = "[\(currentFootnoteNum)]"
                    var sup = AttributedString(label)
                    // Matches `FormattedText.tsx:25,121-125` on iOS: inline `Manrope-Regular @ 0.75x`, `#3498db`, zero baseline shift.
                    sup.font = BayaanFont.ui(size: supSize, weight: .regular)
                    sup.foregroundColor = footnoteBlue
                    let safeId = (currentFootnoteId.isEmpty ? currentFootnoteNum : currentFootnoteId)
                        .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? currentFootnoteNum
                    let safeNum = currentFootnoteNum
                        .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? currentFootnoteNum
                    if let url = URL(string: "bayaan-footnote://fn/\(safeId)/\(safeNum)") {
                        sup.link = url
                    }
                    result.append(sup)
                }
                inFootnote = false
                currentFootnoteId = ""
                currentFootnoteNum = ""
            default:
                if inFootnote {
                    currentFootnoteNum += token
                } else {
                    // Strip any stray unrecognized tags (e.g. `<span>`) cleanly
                    let plain = token.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                    guard !plain.isEmpty else { continue }
                    var seg = AttributedString(plain)
                    let baseFont = BayaanFont.ui(size: baseFontSize, weight: isBold ? .bold : .regular)
                    seg.font = isItalic ? baseFont.italic() : baseFont
                    seg.foregroundColor = textColor
                    if isUnderline {
                        seg.underlineStyle = .single
                    }
                    result.append(seg)
                }
            }
        }
        return result
    }

    private static func decodeBasicEntities(_ input: String) -> String {
        input
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }
}
