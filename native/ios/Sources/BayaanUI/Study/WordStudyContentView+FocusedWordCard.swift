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

    func irabEntryRow(_ entry: IrabEntryModel) -> some View {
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
}
