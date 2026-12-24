import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

extension WordStudyContentView {
    // MARK: - Fixed RTL Word Stepper Bar (`WordStudyContent.tsx:616-638`)

    /// Physical LEFT = Next Word (`←`), Physical RIGHT = Prev Word (`→`), matching Quran RTL order in BOTH locales!
    var rtlWordStepperFooter: some View {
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

    func announceWordStep(_ word: WbwWord, index: Int, total: Int) {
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
