import BayaanCoreModels
import SwiftUI

extension VerseActionsSheetView {
    // MARK: - Drill-In Sub-Screen Container (< Back Header)

    var drillInContainer: some View {
        VStack(spacing: BayaanScale.ms(10)) {
            // Top < Back header row (`VerseActionsSheet.tsx:1018-1076`)
            HStack {
                Button {
                    handleBackAction()
                } label: {
                    HStack(spacing: BayaanScale.ms(2)) {
                        BayaanSheetVectorIcon(
                            .featherChevronLeft,
                            size: BayaanScale.ms(16),
                            color: themeSpec.text
                        )
                        Text(store.activeScreen.localizedTitle(engine: engine, language: uiLanguage))
                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: uiLanguage))
                    }
                    .foregroundStyle(themeSpec.text)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .bayaanPointerHover(cornerRadius: 8)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("verse_actions_back")

                Spacer()

                if !store.wordStudyOnly && store.activeScreen != .share {
                    Text(ListeningFormatting.localizeDigits(store.shownLabel, language: uiLanguage))
                        .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .semibold, language: uiLanguage))
                        .foregroundStyle(secondaryInkColor)
                        .padding(.horizontal, BayaanScale.ms(9))
                        .padding(.vertical, BayaanScale.ms(3))
                        .background(
                            themeSpec.text.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
                        )
                }

                if showsPagerScreen, let openContentSettingsAction {
                    contentSettingsButton(action: openContentSettingsAction)
                }
            }
            .padding(.horizontal, BayaanScale.ms(20))
            .padding(.top, store.activeScreen == .share ? BayaanScale.ms(19.3) : BayaanScale.ms(16))

            if store.isLoading {
                Spacer()
                ProgressView().tint(themeSpec.text)
                Spacer()
            } else if store.activeScreen == .wordStudy {
                // Word Study manages its own ScrollView + fixed RTL Word Stepper Footer!
                WordStudyContentView(
                    store: store,
                    language: uiLanguage,
                    tajweedEnabled: tajweedEnabled,
                    themeSpec: themeSpec,
                    onPlayWordAudio: { word in
                        playWordClip(word)
                    }
                )
            } else if store.activeScreen == .share {
                // Inline 2-Theme Dynamic-Height Share Card Studio (`ShareContent.tsx` 1:1) manages its own ScrollView!
                shareVerseSubScreen
            } else {
                drillInScroll

                if showsPagerScreen {
                    verseStepperFooter
                        .padding(.horizontal, BayaanScale.ms(20))
                        .padding(.bottom, BayaanScale.ms(14))
                }
            }
        }
    }

    /// A turned page and another tafsir start at the top (`TafseerContent.tsx`, `TranslationContent.tsx`).
    /// A new tafsir scrolls up instead of making the view anew, so its row of chips stays where it is.
    private var drillInScroll: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                drillInContent
                    .id("drill_in_top")
            }
            .onChange(of: store.selectedTafseerId) { _, _ in
                if store.activeScreen == .tafseer {
                    proxy.scrollTo("drill_in_top", anchor: .top)
                }
            }
        }
        .id(store.pagerPage?.label)
    }

    private var drillInContent: some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
            if shouldShowArabicPreviewBox {
                arabicPreviewBox
            }
            drillInBody
            if showsPagerScreen {
                dividedVerseNotes
            }
        }
        .padding(.horizontal, BayaanScale.ms(20))
        .padding(.bottom, BayaanScale.ms(16))
    }

    private var shouldShowArabicPreviewBox: Bool {
        guard !store.shownArabicText.isEmpty else { return false }
        switch store.activeScreen {
        case .wordByWord, .wordStudy, .rootSearch, .share:
            return false
        default:
            return true
        }
    }

    @ViewBuilder
    private var drillInBody: some View {
        switch store.activeScreen {
        case .menu, .wordStudy:
            EmptyView()

        case .highlight:
            highlightSubScreen

        case .note:
            personalNoteSubScreen

        case .share:
            shareVerseSubScreen

        case .translation:
            TranslationStudyView(
                translations: store.shownTranslations,
                availableEditions: store.availableTranslations,
                selectedEditionIds: store.selectedTranslationIds,
                otherTranslations: store.shownOtherTranslations,
                fontScale: store.fontScale,
                themeSpec: themeSpec,
                engine: engine,
                onFontScaleChange: { store.setFontScale($0) },
                onToggleEdition: { id in
                    onToggleTranslationEdition?(id)
                    store.toggleTranslationEdition(id)
                },
                onReorderEdition: { from, to in
                    onReorderTranslationEdition?(from, to)
                    store.reorderTranslationEdition(fromIndex: from, toIndex: to)
                }
            )

        case .tafseer:
            TafseerStudyView(
                tafseer: store.tafseer,
                availableTafaseer: store.availableTafaseer,
                selectedTafseerId: store.selectedTafseerId,
                fontScale: store.fontScale,
                themeSpec: themeSpec,
                engine: engine,
                onSelectTafseer: { store.selectTafseerEdition($0) },
                onFontScaleChange: { store.setFontScale($0) },
                onOpenSettings: openContentSettingsAction
            )

        case .theme:
            AyahThemesStudyView(
                themeInfo: store.ayahTheme,
                rewayah: store.rewayah,
                surahs: store.surahs,
                themeSpec: themeSpec,
                engine: engine,
                onJumpToVerse: { target in
                    jumpToRelatedVerse(target)
                }
            )

        case .wordByWord:
            wordByWordSubScreen

        case .rootSearch:
            RootSearchStudyView(
                store: store,
                searchState: store.rootSearchState,
                themeSpec: themeSpec,
                onJumpToVerse: { target in
                    jumpToRelatedVerse(target)
                },
                onOpenHit: { target, positions in
                    openRootResult(target, positions: positions)
                }
            )

        case .similarVerses:
            SimilarVersesStudyView(
                sourceVerseKey: store.verseKey,
                rewayah: store.rewayah,
                matches: store.similarVerseMatches,
                verseArabicPreviews: store.similarArabicPreviews,
                surahs: store.surahs,
                themeSpec: themeSpec,
                engine: engine,
                renderer: previewRenderer,
                onJumpToVerse: { target in
                    jumpToRelatedVerse(target)
                }
            )

        case .sharedPhrases:
            SharedPhrasesStudyView(
                sourceVerseKey: store.verseKey,
                rewayah: store.rewayah,
                phraseTexts: store.sharedPhraseTexts,
                phraseGroups: store.sharedPhraseGroups,
                verseArabicPreviews: store.similarArabicPreviews,
                surahs: store.surahs,
                themeSpec: themeSpec,
                engine: engine,
                renderer: previewRenderer,
                onResolveTajweedSpans: { target, text in
                    tajweedEnabled ? store.rustTajweedSpans(forText: text, verseKey: target, darkMode: themeSpec.isDark) : []
                },
                onResolvePreview: { target in
                    store.arabicPreview(for: target)
                },
                onJumpToVerse: { target in
                    jumpToRelatedVerse(target)
                }
            )
        }
    }

    /// Notes under a translation or tafsir of a Hafs verse that the rewayah divides.
    private var dividedVerseNotes: some View {
        ForEach(store.pagerNotes(language: uiLanguage), id: \.self) { note in
            Text(note)
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: uiLanguage))
                .foregroundStyle(verseRefColor)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var verseStepperFooter: some View {
        HStack {
            Button {
                _ = store.stepToAdjacentVerse(delta: -1)
            } label: {
                HStack(spacing: BayaanScale.ms(4)) {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: BayaanScale.ms(12), weight: .semibold))
                    Text(tr("reader:playerBar.previousAyah", en: "Previous ayah", ar: "الآية السابقة"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: uiLanguage))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .bayaanPointerHover(cornerRadius: 8)
            }
            .disabled(store.pagerPage?.hasPrevious != true)

            Spacer()

            Text(ListeningFormatting.localizeDigits(store.shownLabel, language: uiLanguage))
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: uiLanguage))
                .foregroundStyle(secondaryInkColor)

            Spacer()

            Button {
                _ = store.stepToAdjacentVerse(delta: 1)
            } label: {
                HStack(spacing: BayaanScale.ms(4)) {
                    Text(tr("reader:playerBar.nextAyah", en: "Next ayah", ar: "الآية التالية"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: uiLanguage))
                    Image(systemName: "chevron.forward")
                        .font(.system(size: BayaanScale.ms(12), weight: .semibold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .bayaanPointerHover(cornerRadius: 8)
            }
            .disabled(store.pagerPage?.hasNext != true)
        }
        .tint(themeSpec.text)
    }

    func playWordClip(_ word: WbwWord) {
        // Strictly uses Rust 1-based word-only URL (`https://audio.qurancdn.com/wbw/{S3}_{A3}_{P3}.mp3`)
        // played through the isolated `.word` channel so active `.mushaf` recitation queue is never clobbered.
        let url = store.wbwAudioUrl(for: word)
        guard !url.isEmpty else { return }
        WordPronunciationPlayer.shared.playWord(
            verseKey: word.verseKey,
            position: word.position,
            url: url,
            engine: engine
        )
    }

    func openRootResult(_ target: VerseKey, positions: [UInt32]) {
        guard let onOpenVerseWords else {
            jumpToRelatedVerse(target)
            return
        }
        dismiss()
        onOpenVerseWords(target, positions)
    }

    func jumpToRelatedVerse(_ target: VerseKey) {
        if let onJumpToVerse {
            dismiss()
            onJumpToVerse(target)
        } else {
            store.loadForVerse(target, rewayah: store.rewayah)
            store.openScreen(.menu)
        }
    }
}
