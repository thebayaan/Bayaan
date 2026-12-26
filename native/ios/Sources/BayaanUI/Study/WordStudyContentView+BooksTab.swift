import BayaanCoreModels
import SwiftUI

extension WordStudyContentView {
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
    var booksTabContent: some View {
        if store.wordStudyBooksTab?.loadFailed == true {
            irabLoadFailure {
                store.loadBooksTabIfNeeded()
            }
        } else {
            bookList
        }
    }

    @ViewBuilder
    private var bookList: some View {
        let groups = bookGroups
        VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
            booksFootnote(
                tr(
                    "sheets:irab.booksNote",
                    en: "Each passage is the page of the book that discusses this verse, so it can also cover the verses around it.",
                    ar: "كل مقطع هو صفحة الكتاب التي تتناول هذه الآية، فقد تشمل الآيات المجاورة أيضًا."
                ),
                size: BayaanScale.ms(11.5)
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
                size: BayaanScale.ms(11)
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
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                .foregroundStyle(themeSpec.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        ForEach(group.books) { book in
            bookCard(book, groupId: group.id)
        }
    }

    private func bookCard(_ book: IrabBookPassagesModel, groupId: String) -> some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(8)) {
            VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                Text(book.bookNameAr)
                    .font(irabFont(BayaanScale.ms(19)).bold())
                    .foregroundStyle(themeSpec.text)
                if !book.authorAr.isEmpty {
                    Text(book.authorAr)
                        .font(irabFont(BayaanScale.ms(14)))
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
        .padding(BayaanScale.ms(14))
        .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
                .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
        )
        .environment(\.layoutDirection, .rightToLeft)
    }

    @ViewBuilder
    private func passageText(_ passage: IrabPassageModel, key: String) -> some View {
        // A book's page holds no word references, and its own digits stay as printed.
        let isOpen = expandedPassageKeys.contains(key)
        Text(IrabPassageCut.shown(passage.text, open: isOpen))
            .font(irabFont(BayaanScale.ms(17) * irabScale))
            .lineSpacing(BayaanScale.ms(6))
            .foregroundStyle(themeSpec.text)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        if IrabPassageCut.isLong(passage.text) {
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
            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
            .foregroundStyle(themeSpec.text)
            .padding(.horizontal, BayaanScale.ms(8))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .bayaanPointerHover(cornerRadius: BayaanScale.ms(8))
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
                .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.65))
            } else {
                Text("ج \(partDigits)")
                    .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: .ar))
                    .foregroundStyle(themeSpec.textSecondary.opacity(0.65))
            }
        }
    }
}
