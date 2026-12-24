import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

extension VerseActionsSheetView {
    // MARK: - 4 Stacked Grouped Cards Actions Hub (`origin/develop` VerseActionsSheet.tsx)

    var fourCardMenu: some View {
        VStack(spacing: 0) {
            // Header: Centered Surah Name (`Manrope-Bold @ms(18)`) + Verse Ref (`Manrope-Medium @ms(13) textTertiary`)
            VStack(spacing: BayaanScale.ms(2)) {
                Text(store.localizedSurahTitle(language: uiLanguage))
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: uiLanguage))
                    .foregroundStyle(themeSpec.text)
                    .multilineTextAlignment(.center)
                HStack(spacing: 6) {
                    Text(ListeningFormatting.localizeDigits(store.rangeLabel, language: uiLanguage))
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: uiLanguage))
                        .foregroundStyle(verseRefColor)
                    if store.rewayah != .hafs {
                        Text("· \(BayaanPlayerStudyL10n.shortRewayah(store.rewayah, engine: engine, language: uiLanguage))")
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: uiLanguage))
                            .foregroundStyle(secondaryInkColor)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, BayaanScale.ms(4))
            .padding(.bottom, BayaanScale.ms(14))

            ViewThatFits(in: .vertical) {
                fourCardsStack
                ScrollView(showsIndicators: false) {
                    fourCardsStack
                }
                .accessibilityIdentifier("verse_actions_hub")
            }
        }
        .padding(.horizontal, BayaanScale.ms(20))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("verse_actions_hub")
    }

    private var fourCardsStack: some View {
        VStack(spacing: BayaanScale.ms(8)) {
            // Card 1: LISTEN
            groupedCard {
                menuRow(
                    label: store.isRange
                        ? tr("sheets:verseActions.playSelection", en: "Play Selection", ar: "تشغيل التحديد")
                        : tr("sheets:verseActions.playFromHere", en: "Play from Here", ar: "التشغيل من هنا"),
                    identifier: "verse_action_play",
                    iconView: {
                        BayaanIconView(.play, size: BayaanScale.ms(18), color: themeSpec.text)
                    }
                ) {
                    let start = store.selectionStartVerse
                    let end: VerseKey? = store.isRange && store.selectionEndVerse != start
                        ? store.selectionEndVerse
                        : nil
                    if let onPlaySelection {
                        onPlaySelection(start, end)
                    } else {
                        player.playVerse(start, surahName: store.localizedSurahTitle(language: uiLanguage))
                    }
                    dismiss()
                }
                cardDivider
                menuRow(
                    label: tr("sheets:verseActions.repeat", en: "Repeat", ar: "تكرار"),
                    identifier: "verse_action_repeat",
                    iconView: {
                        BayaanIconView(.repeat, size: BayaanScale.ms(24), color: themeSpec.text)
                    }
                ) {
                    let start = store.selectionStartVerse
                    let end = store.selectionEndVerse
                    if let onRepeatRange {
                        onRepeatRange(start, end)
                    } else if let onRepeatVerse {
                        onRepeatVerse(start)
                    } else if let onPlaySelection {
                        onPlaySelection(start, end != start ? end : nil)
                    } else {
                        player.playVerse(start, surahName: store.localizedSurahTitle(language: uiLanguage))
                    }
                    dismiss()
                }
            }

            // Card 2: STUDY (Annotations — flat 1-tap bookmark matching origin/develop, strictly monochrome icons)
            groupedCard {
                menuRow(
                    label: store.isBookmarked
                        ? tr("sheets:verseActions.removeBookmark", en: "Remove Bookmark", ar: "إزالة العلامة المرجعية")
                        : tr("sheets:verseActions.bookmark", en: "Bookmark", ar: "إضافة علامة مرجعية"),
                    identifier: "verse_action_bookmark",
                    iconView: {
                        BayaanSheetVectorIcon(
                            store.isBookmarked ? .featherMinusCircle : .featherBookmark,
                            size: BayaanScale.ms(18),
                            color: themeSpec.text
                        )
                    }
                ) {
                    store.toggleBookmark(pageNumber: selectionPageNumber)
                    dismiss()
                }
                cardDivider
                menuRow(
                    label: tr("sheets:verseActions.highlight", en: "Highlight", ar: "تظليل"),
                    identifier: "verse_action_highlight",
                    iconView: {
                        BayaanIconView(.highlight, size: BayaanScale.ms(18), color: themeSpec.text)
                    },
                    trailingView: {
                        if let active = store.activeHighlight {
                            Circle()
                                .fill(activeHighlightSwatchColor(for: active.colorHex))
                                .frame(width: BayaanScale.ms(14), height: BayaanScale.ms(14))
                                .overlay(
                                    Circle().strokeBorder(
                                        themeSpec.text.opacity(themeSpec.isDark ? 0.35 : 0.28),
                                        lineWidth: 1.25
                                    )
                                )
                                .accessibilityHidden(true)
                        }
                    }
                ) {
                    store.openScreen(.highlight)
                }
                cardDivider
                menuRow(
                    label: tr("sheets:verseActions.addNote", en: "Add Note", ar: "إضافة ملاحظة"),
                    identifier: "verse_action_note",
                    iconView: {
                        BayaanSheetVectorIcon(.pageQuill, size: BayaanScale.ms(18), color: themeSpec.text)
                    }
                ) {
                    store.openScreen(.note)
                }
            }

            // Card 3: EXPLORE (Exact `origin/develop` gating — NO RFC-018 Community Reflections!)
            groupedCard {
                menuRow(
                    label: tr("sheets:verseActions.translation", en: "Translation", ar: "الترجمة"),
                    identifier: "verse_action_translation",
                    iconView: {
                        BayaanSheetVectorIcon(.mciTranslate, size: BayaanScale.ms(19), color: themeSpec.text)
                    }
                ) {
                    store.openScreen(.translation)
                }

                if !store.isRange {
                    cardDivider
                    menuRow(
                        label: tr("sheets:verseActions.tafseer", en: "Tafseer", ar: "التفسير"),
                        identifier: "verse_action_tafseer",
                        iconView: {
                            BayaanSheetVectorIcon(.stackedVolumes, size: BayaanScale.ms(18), color: themeSpec.text)
                        }
                    ) {
                        store.openScreen(.tafseer)
                    }
                    cardDivider
                    menuRow(
                        label: tr("sheets:verseActions.theme", en: "Theme", ar: "الموضوع"),
                        identifier: "verse_action_theme",
                        iconView: {
                            BayaanSheetVectorIcon(.groupedLines, size: BayaanScale.ms(18), color: themeSpec.text)
                        }
                    ) {
                        store.openScreen(.theme)
                    }
                    cardDivider
                    menuRow(
                        label: tr("sheets:verseActions.wordByWord", en: "Word by Word", ar: "كلمة بكلمة"),
                        identifier: "verse_action_wbw",
                        iconView: {
                            BayaanSheetVectorIcon(.breakdown, size: BayaanScale.ms(18), color: themeSpec.text)
                        }
                    ) {
                        store.openScreen(.wordByWord)
                    }
                }

                // Word Study (allowed for BOTH single verse AND multi-verse range; NO trailing Arabic hint)
                cardDivider
                menuRow(
                    label: tr("sheets:verseActions.wordStudy", en: "Word Study", ar: "دراسة الكلمات"),
                    identifier: "verse_action_word_study",
                    iconView: {
                        BayaanSheetVectorIcon(.mciFileTreeOutline, size: BayaanScale.ms(18), color: themeSpec.text)
                    }
                ) {
                    store.openScreen(.wordStudy, fromWbw: false)
                }

                // TWO DISTINCT similarity screens gated on single whole Hafs verse & QUL availability
                if store.hasSimilarVerses && !store.isRange {
                    cardDivider
                    menuRow(
                        label: tr("sheets:verseActions.similarVerses", en: "Similar Verses", ar: "آيات متشابهة"),
                        identifier: "verse_action_similar",
                        iconView: {
                            BayaanSheetVectorIcon(.mirrorWaves, size: BayaanScale.ms(18), color: themeSpec.text)
                        }
                    ) {
                        store.openScreen(.similarVerses)
                    }
                }

                if store.hasSharedPhrases && !store.isRange {
                    cardDivider
                    menuRow(
                        label: tr("sheets:verseActions.sharedPhrases", en: "Shared Phrases", ar: "عبارات مشتركة"),
                        identifier: "verse_action_phrases",
                        iconView: {
                            BayaanSheetVectorIcon(.chainLinks, size: BayaanScale.ms(18), color: themeSpec.text)
                        }
                    ) {
                        store.openScreen(.sharedPhrases)
                    }
                }
            }

            // Card 4: SHARE
            groupedCard {
                menuRow(
                    label: tr("common:actions.copy", en: "Copy", ar: "نسخ"),
                    identifier: "verse_action_copy",
                    iconView: {
                        BayaanIconView(.copy, size: BayaanScale.ms(18), color: themeSpec.text)
                    }
                ) {
                    copyAndClose()
                }
                cardDivider
                menuRow(
                    label: tr("common:actions.share", en: "Share", ar: "مشاركة"),
                    identifier: "verse_action_share",
                    iconView: {
                        BayaanIconView(.share, size: BayaanScale.ms(18), color: themeSpec.text)
                    }
                ) {
                    store.openScreen(.share)
                }
            }
        }
        .padding(.bottom, BayaanScale.ms(30))
    }

    private func groupedCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        BayaanSheetGroupedCard(
            textColor: themeSpec.text,
            cornerRadius: BayaanScale.ms(12),
            content: content
        )
    }

    private var cardDivider: some View {
        BayaanSheetCardDivider(
            textColor: themeSpec.text,
            horizontalInset: BayaanScale.ms(14)
        )
    }

    private func activeHighlightSwatchColor(for colorHex: String) -> Color {
        let cleaned = colorHex.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = BayaanHighlightPalette.swatches.first(where: {
            $0.hex.caseInsensitiveCompare(cleaned) == .orderedSame
                || $0.key.caseInsensitiveCompare(cleaned) == .orderedSame
        }) {
            return match.swatchColor
        }
        return Color(hexString: cleaned) ?? BayaanHighlightPalette.swatches[0].swatchColor
    }

    private func menuRow<IconView: View>(
        label: String,
        identifier: String? = nil,
        @ViewBuilder iconView: () -> IconView,
        action: @escaping () -> Void
    ) -> some View {
        menuRow(
            label: label,
            identifier: identifier,
            iconView: iconView,
            trailingView: { EmptyView() },
            action: action
        )
    }

    private func menuRow<IconView: View, TrailingView: View>(
        label: String,
        identifier: String? = nil,
        @ViewBuilder iconView: () -> IconView,
        @ViewBuilder trailingView: () -> TrailingView,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: BayaanScale.ms(10)) {
                iconView()
                Text(label)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: uiLanguage))
                    .foregroundStyle(themeSpec.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
                trailingView()
            }
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(11))
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(VerseActionRowButtonStyle(highlightColor: themeSpec.text.opacity(0.06)))
        .accessibilityIdentifier(identifier ?? label)
    }

    /// Copy puts the verses, their translation and the reference on the clipboard and closes the sheet.
    func copyAndClose() {
        #if os(iOS)
        BayaanHaptics.impact(.light)
        #endif
        copyToClipboard(store.formatForClipboard(preset: .bothWithCitation, language: uiLanguage))
        dismiss()
    }

    private func copyToClipboard(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}

private struct VerseActionRowButtonStyle: ButtonStyle {
    let highlightColor: Color
    @State private var isHovered: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                configuration.isPressed
                    ? highlightColor
                    : (isHovered ? highlightColor.opacity(0.67) : Color.clear)
            )
            .onHover { hovering in
                isHovered = hovering
            }
    }
}
