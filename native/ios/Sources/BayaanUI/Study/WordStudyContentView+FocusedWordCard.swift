import BayaanCoreModels
import SwiftUI

extension WordStudyContentView {
    @ViewBuilder
    var focusedWordCard: some View {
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

        VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
            // 1. Header: Hafs chip (if non-Hafs), calligraphy word, gloss, Play pill & reference
            VStack(spacing: BayaanScale.ms(6)) {
                if store.rewayah != .hafs {
                    Text(tr("content:rewayah.short.hafs", en: "Hafs", ar: "حفص"))
                        .font(BayaanFont.ui(size: StudyTypeScale.caption, weight: .semibold, language: language))
                        .foregroundStyle(themeSpec.text)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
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
                        .font(BayaanFont.ui(size: StudyTypeScale.callout, weight: .regular, language: language))
                        .foregroundStyle(themeSpec.textSecondary)
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: BayaanScale.ms(12)) {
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
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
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
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: language))
                    .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .padding(.top, BayaanScale.ms(2))
                }
            }
            .frame(maxWidth: .infinity)

            // 2. Cross-Rewayah Readings Section (`WordReadingsSection.tsx`)
            Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)
            readingsSection

            // 3. Collapsible I'rab (الإعراب)
            if irabLoadFailed || focusedIrab.map({ !$0.entries.isEmpty || $0.agreed }) == true {
                Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)
                DisclosureGroup(isExpanded: $irabExpanded) {
                    if irabLoadFailed {
                        irabLoadFailure {
                            store.retryWordStudyLoad()
                        }
                        .padding(.top, BayaanScale.ms(6))
                    } else if let focusedIrab {
                        VStack(alignment: .leading, spacing: BayaanScale.ms(8)) {
                            // Two lines of a word can be the same text, so the index is the identity.
                            ForEach(Array(focusedIrab.entries.enumerated()), id: \.offset) { _, entry in
                                irabEntryRow(entry)
                            }
                            if focusedIrab.agreed {
                                irabAgreedRow
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, BayaanScale.ms(6))
                        .environment(\.layoutDirection, .rightToLeft)
                    }
                } label: {
                    Text(tr("sheets:verseActions.irab", en: "I'rab", ar: "الإعراب"))
                        .font(BayaanFont.ui(size: StudyTypeScale.callout, weight: .bold, language: language))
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
                    VStack(spacing: BayaanScale.ms(8)) {
                        if let rootFact {
                            HStack {
                                Text(rootFact.label)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: language))
                                    .foregroundStyle(themeSpec.textSecondary.opacity(0.80))
                                Spacer()
                                Button {
                                    store.openRootSearch(root: rootFact.value, initialLemma: lemmaFact?.value)
                                } label: {
                                    HStack(spacing: BayaanScale.ms(6)) {
                                        Text(rootFact.value)
                                            .font(irabFont(BayaanScale.ms(15.5)).bold())
                                        Image(systemName: "magnifyingglass")
                                            .font(.system(size: BayaanScale.ms(13), weight: .semibold))
                                    }
                                    .foregroundStyle(themeSpec.text)
                                    .padding(.horizontal, BayaanScale.ms(10))
                                    .padding(.vertical, BayaanScale.ms(5))
                                    .background(themeSpec.text.opacity(0.10), in: Capsule())
                                    .bayaanPointerHover(cornerRadius: BayaanScale.ms(14))
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("word_study_root_chip")
                                .accessibilityLabel(
                                    WordStudyTextFormatter.searchRootLabel(rootFact.value, engine: store.engine, language: language)
                                )
                            }
                        }

                        if let lemmaFact {
                            let resolvedLemma = linkedText(lemmaFact.value)
                            HStack {
                                Text(lemmaFact.label)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: language))
                                    .foregroundStyle(themeSpec.textSecondary.opacity(0.80))
                                Spacer()
                                Text(resolvedLemma)
                                    .font(irabFont(BayaanScale.ms(15.5)))
                                    .foregroundStyle(themeSpec.text)
                                    .tint(themeSpec.accent)
                                    .environment(\.layoutDirection, .rightToLeft)
                            }
                        }

                        let headed = rootFact != nil || lemmaFact != nil
                        let visibleOthers = IrabCardRules.shownFacts(otherFacts, headed: headed, showMore: morphShowMore)
                        ForEach(visibleOthers) { fact in
                            let resolvedFactValue = linkedText(fact.value)
                            let isArabicValue = WordStudyTextFormatter.containsArabicScript(
                                String(resolvedFactValue.characters)
                            )
                            let valueFont: Font = isArabicValue
                                ? irabFont(BayaanScale.ms(15.5))
                                : BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .semibold, language: language)
                            HStack {
                                Text(fact.label)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: language))
                                    .foregroundStyle(themeSpec.textSecondary.opacity(0.80))
                                Spacer()
                                Text(resolvedFactValue)
                                    .font(valueFont)
                                    .foregroundStyle(themeSpec.text)
                                    .tint(themeSpec.accent)
                                    .environment(\.layoutDirection, isArabicValue ? .rightToLeft : (language.isRTL ? .rightToLeft : .leftToRight))
                            }
                        }

                        if headed && !otherFacts.isEmpty {
                            let toggleLabel = morphShowMore
                                ? tr("common:actions.showLess", en: "Show less", ar: "عرض أقل")
                                : tr("common:actions.showMore", en: "Show more", ar: "عرض المزيد")
                            Button {
                                morphShowMore.toggle()
                            } label: {
                                moreLabel(toggleLabel)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.top, BayaanScale.ms(6))
                } label: {
                    Text(tr("sheets:irab.morphology", en: "Morphology (ṣarf)", ar: "الصرف"))
                        .font(BayaanFont.ui(size: StudyTypeScale.callout, weight: .bold, language: language))
                        .foregroundStyle(themeSpec.text)
                }
                .tint(themeSpec.textSecondary)
            }

            // 5. Inline Gharib al-Quran (Arabic Meaning) for selected word
            if !wordGharib.isEmpty {
                let gharibTitle = tr("sheets:wordStudy.gharib.title", en: "Arabic meaning", ar: "معنى الكلمة")
                Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)
                VStack(alignment: .leading, spacing: BayaanScale.ms(8)) {
                    Text(language == .ar ? gharibTitle : gharibTitle.uppercased())
                        .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: language))
                        .tracking(BayaanTypographyRegistry.safeTracking(1.1, for: language))
                        .foregroundStyle(themeSpec.textSecondary.opacity(0.70))
                        .frame(maxWidth: .infinity, alignment: .leading)

                    ForEach(wordGharib) { entry in
                        let isLong = entry.gloss.count > 320
                        let isOpen = expandedGharibIds.contains(entry.id)
                        let shownGloss = (isLong && !isOpen)
                            ? String(entry.gloss.prefix(320)) + "…"
                            : entry.gloss

                        VStack(alignment: .leading, spacing: BayaanScale.ms(5)) {
                            // The mushaf's own words of a longer span; never the book's headword.
                            if let quote = GharibQuote.text(of: entry, in: activeWords) {
                                Text("«\(quote)»")
                                    .font(MushafFontLoader.shared.arabicReadingFont(size: BayaanScale.ms(20), weight: .semibold))
                                    .foregroundStyle(themeSpec.text)
                            }
                            Text(shownGloss)
                                .font(BayaanFont.ui(size: BayaanScale.ms(14.5) * irabScale, weight: .regular, language: .ar))
                                .foregroundStyle(themeSpec.text)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if isLong {
                                Button {
                                    if isOpen { expandedGharibIds.remove(entry.id) } else { expandedGharibIds.insert(entry.id) }
                                } label: {
                                    moreLabel(
                                        isOpen
                                            ? tr("common:actions.showLess", en: "Show less", ar: "عرض أقل")
                                            : tr("common:actions.showMore", en: "Show more", ar: "عرض المزيد")
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                            if let src = gharibSourcesById[entry.sourceId] {
                                Text("\(src.nameAr) — \(src.authorAr)")
                                    .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: .ar))
                                    .foregroundStyle(themeSpec.textSecondary.opacity(0.72))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(BayaanScale.ms(10))
                        .background(themeSpec.background.opacity(0.55), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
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
        .padding(BayaanScale.ms(14))
        .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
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
                .font(BayaanFont.ui(size: StudyTypeScale.callout, weight: .semibold, language: language))
                .foregroundStyle(themeSpec.text)
                .padding(.horizontal, BayaanScale.ms(14))
                .padding(.vertical, BayaanScale.ms(6))
                .background(themeSpec.text.opacity(0.08), in: Capsule())
                .bayaanPointerHover(cornerRadius: BayaanScale.ms(14))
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
            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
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
        let notes = slot.map { WordReadings.notes(of: $0) }
        // An index that cannot be read says nothing about the word.
        let currentText: String? = rows == nil
            ? nil
            : WordReadings.currentText(
                slot: slot,
                verseKey: verseKey,
                position: position,
                rewayah: rewayah,
                mushafWords: { store.dataSource?.getMushafWordSlots(verseKey: verseKey, rewayah: rewayah) ?? [] }
            )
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
        VStack(alignment: .leading, spacing: BayaanScale.ms(8)) {
            Text(language == .ar ? rasmTitle : rasmTitle.uppercased())
                .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: language))
                .tracking(BayaanTypographyRegistry.safeTracking(1.1, for: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.70))
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
                RasmUnitView(
                    unit: unit,
                    mushafText: unit.mushafText(in: activeWords),
                    arabicSize: BayaanScale.ms(20),
                    language: language,
                    themeSpec: themeSpec,
                    engine: store.engine
                )
                if let rasmCitation {
                    Text(rasmCitation)
                        .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
                        .foregroundStyle(themeSpec.textSecondary.opacity(0.72))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
                        .accessibilityIdentifier("word_study_rasm_source")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(BayaanScale.ms(10))
            .background(themeSpec.background.opacity(0.55), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
        }
    }

    /// A line drawn by its kind (`IrabContent.tsx`, `EntryRow`). The callers lay it out right to left,
    /// so the leading edge is the physical right.
    func irabEntryRow(_ entry: IrabEntryModel) -> some View {
        let isPhrase = entry.kind == .phrase
        let isAlt = entry.kind == .alt
        return irabEntryLines(entry)
            .padding(.leading, isPhrase ? 8 : 0)
            .overlay(alignment: .leading) {
                if isPhrase {
                    Rectangle().fill(themeSpec.accent.opacity(0.45)).frame(width: BayaanScale.ms(2))
                }
            }
            .padding(.horizontal, isAlt ? 8 : 0)
            .padding(.vertical, isAlt ? 3 : 0)
            .background(themeSpec.accent.opacity(isAlt ? 0.07 : 0), in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous))
    }

    private func irabEntryLines(_ entry: IrabEntryModel) -> some View {
        let resolvedText = linkedText(entry.text)
        let label = IrabCardRules.label(of: entry, engine: store.engine, language: language)
        let dimmed: Double = entry.kind == .phrase ? 0.82 : (entry.kind == .implied ? 0.75 : 1)
        return VStack(alignment: .leading, spacing: BayaanScale.ms(3)) {
            if !label.isEmpty {
                Text(label)
                    .font(irabFont(BayaanScale.ms(17)).bold())
                    // The accent tells the label from its line: only the Regular face is bundled.
                    .foregroundStyle(themeSpec.accent)
            }
            Text(resolvedText)
                .font(irabFont(BayaanScale.ms(17) * irabScale))
                .foregroundStyle(themeSpec.text.opacity(dimmed))
                .tint(themeSpec.accent)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Show more" and "Show less", with room for a finger.
    private func moreLabel(_ text: String) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
            .foregroundStyle(themeSpec.text)
            .padding(.horizontal, BayaanScale.ms(8))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .bayaanPointerHover(cornerRadius: BayaanScale.ms(8))
    }

    /// Both analyses read the word the same way.
    var irabAgreedRow: some View {
        HStack(spacing: BayaanScale.ms(5)) {
            BayaanIconView(.check, size: BayaanScale.ms(14), color: themeSpec.text.opacity(0.70))
            Text(
                tr(
                    "sheets:irab.agreed",
                    en: "Confirmed by two independent analyses",
                    ar: "متفق عليه في تحليلين مستقلين"
                )
            )
            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
            .foregroundStyle(themeSpec.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
    }

    /// The reader's text size on the i'rab and book passages.
    var irabScale: CGFloat {
        CGFloat(min(max(0.85, store.fontScale), 1.4))
    }

    /// The face of the i'rab, the words it quotes and the books (`IrabContent.tsx`, `ARABIC_FONT`).
    func irabFont(_ size: CGFloat) -> Font {
        MushafFontLoader.shared.scheherazadeRegularFont(size: size)
    }
}
