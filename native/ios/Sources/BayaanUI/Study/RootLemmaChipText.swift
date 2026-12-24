import BayaanCoreModels
import Foundation

/// The labels of a root search's lemma chips (`RootLemmaChips.tsx`). They count words, not ayahs: the
/// root's words on "All forms" and each lemma's own.
enum RootLemmaChipText {
    static func allForms(
        _ title: String,
        root: QuranRootModel?,
        lemmas: [QuranRootLemmaModel],
        language: LanguageCode
    ) -> String {
        let words = root?.words ?? lemmas.reduce(0) { $0 + $1.words }
        return labelled(title, words: words, language: language)
    }

    /// `otherForms` names the root's words without a lemma. The corpus's homonym number of a form
    /// (مَٰلِك2) is in the app's digits too.
    static func lemma(_ lemma: String?, otherForms: String, words: UInt32, language: LanguageCode) -> String {
        let name = lemma.map { ListeningFormatting.localizeDigits($0, language: language) } ?? otherForms
        return labelled(name, words: words, language: language)
    }

    private static func labelled(_ name: String, words: UInt32, language: LanguageCode) -> String {
        "\(name) (\(ListeningFormatting.localizeDigits("\(words)", language: language)))"
    }
}
