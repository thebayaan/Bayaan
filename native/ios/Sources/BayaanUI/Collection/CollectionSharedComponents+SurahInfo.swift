import BayaanCoreModels
import SwiftUI

// MARK: - Bundled `surahInfo.json` Essay Loader (`data/surahInfo.json`)

private final class CollectionSurahInfoCatalog: @unchecked Sendable {
    struct Entry: Decodable {
        let surahNumber: UInt16
        let surahName: String
        let text: String
        let shortText: String?

        enum CodingKeys: String, CodingKey {
            case surahNumber = "surah_number"
            case surahName = "surah_name"
            case text
            case shortText = "short_text"
        }
    }

    static let shared = CollectionSurahInfoCatalog()

    private let lock = NSLock()
    private var loaded = false
    private var entriesById: [UInt16: Entry] = [:]

    /// The article's blocks, or an empty list when the file has no article for the surah.
    func essayBlocks(for surahId: UInt16) -> [SurahEssayBlock] {
        entry(for: surahId).map { SurahEssayParser.parse($0.text) } ?? []
    }

    private func entry(for surahId: UInt16) -> Entry? {
        lock.lock()
        let alreadyLoaded = loaded
        lock.unlock()
        if !alreadyLoaded {
            loadFromDisk()
        }
        lock.lock()
        defer { lock.unlock() }
        return entriesById[surahId]
    }

    private func loadFromDisk() {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let bundleRes = Bundle.main.resourceURL {
            candidates.append(bundleRes.appendingPathComponent("bayaan_data/data/surahInfo.json"))
            candidates.append(bundleRes.appendingPathComponent("surahInfo.json"))
        }
        if let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            candidates.append(appSupport.appendingPathComponent("Bayaan/bayaan_data/data/surahInfo.json"))
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
        candidates.append(cwd.appendingPathComponent("assets-linked/catalogs/surahInfo.json"))
        candidates.append(cwd.appendingPathComponent("ios/BayaanApp/Resources/bayaan_data/data/surahInfo.json"))

        var parsed: [UInt16: Entry] = [:]
        for url in candidates where fm.fileExists(atPath: url.path) {
            if let data = try? Data(contentsOf: url),
               let rawMap = try? JSONDecoder().decode([String: Entry].self, from: data)
            {
                for (k, v) in rawMap {
                    if let num = UInt16(k) {
                        parsed[num] = v
                    } else {
                        parsed[v.surahNumber] = v
                    }
                }
                break
            }
        }

        lock.lock()
        if !loaded {
            entriesById = parsed
            loaded = true
        }
        lock.unlock()
    }
}

// @ai-start
// MARK: - Surah Article (`SurahOptionsSheet.tsx` & `PlayerOptionsSheet.tsx` surah info)

/// The surah's name, meaning and article. The Learn About Surah sheets of the collection and of
/// the player show the same view; the caller adds the scroll view and the page padding.
public struct SurahInfoArticleView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let surah: SurahMeta

    public init(surah: SurahMeta) {
        self.surah = surah
    }

    public var body: some View {
        let blocks = CollectionSurahInfoCatalog.shared.essayBlocks(for: surah.id)
        VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
            header
            if blocks.isEmpty {
                Text(verbatim: Self.summary(of: surah, language: language))
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                    .foregroundStyle(theme.text)
                    .lineSpacing(4)
            } else {
                article(blocks)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The article is English in every app language, as in RN.
    private func article(_ blocks: [SurahEssayBlock]) -> some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, .leftToRight)
    }

    private var header: some View {
        VStack(spacing: BayaanScale.ms(4)) {
            Text(verbatim: M5Formatting.surahDisplayName(surah, language: language))
                .font(BayaanFont.ui(size: BayaanScale.ms(24), weight: .bold, language: language))
                .foregroundStyle(theme.text)
            if let meaning = M5Formatting.surahMeaning(surah, language: language) {
                Text(verbatim: meaning)
                    .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .medium, language: language))
                    .foregroundStyle(theme.textSecondary)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, BayaanScale.ms(8))
    }

    private func blockView(_ block: SurahEssayBlock) -> some View {
        let markerWidth = BayaanScale.ms(18)
        let markerSpacing = BayaanScale.ms(6)
        // A paragraph without a marker lines up with the text of its list item.
        let indentLevels = max(0, block.listDepth - (block.marker == nil ? 0 : 1))
        return HStack(alignment: .firstTextBaseline, spacing: markerSpacing) {
            if let marker = block.marker {
                Text(verbatim: marker)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: .en))
                    .foregroundStyle(theme.text)
                    .fixedSize()
                    .frame(minWidth: markerWidth, alignment: .trailing)
            }
            styledText(block)
                .lineSpacing(5)
        }
        .padding(.leading, CGFloat(indentLevels) * (markerWidth + markerSpacing))
        .padding(.top, block.isHeading ? BayaanScale.ms(6) : 0)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(block.isHeading ? .isHeader : [])
    }

    private func styledText(_ block: SurahEssayBlock) -> Text {
        let size = BayaanScale.ms(block.isHeading ? 16 : 14)
        var result = Text(verbatim: "")
        for span in block.spans {
            let isBold = block.isHeading || span.isBold
            let font = BayaanFont.ui(size: size, weight: isBold ? .bold : .regular, language: .en)
            var part = Text(verbatim: span.text)
                .font(span.isItalic ? font.italic() : font)
                .foregroundColor(span.isLink ? theme.readableAccent() : theme.text)
            if span.isLink {
                part = part.underline()
            }
            result = result + part
        }
        return result
    }

    /// Shown only when the article file is missing.
    nonisolated static func summary(of surah: SurahMeta, language: LanguageCode) -> String {
        func number(_ value: Int) -> String {
            ListeningFormatting.localizeDigits("\(value)", language: language)
        }
        let id = number(Int(surah.id))
        let page = number(Int(surah.startPage))
        let juz = number(Int(surah.juzStart))
        let verses = number(Int(surah.versesCount))
        if language == .ar {
            return "سورة \(surah.nameArabic) هي السورة رقم \(id) في القرآن الكريم، وتبدأ في الصفحة \(page) من المصحف في الجزء \(juz)، وعدد آياتها \(verses) آية."
        }
        return "\(surah.name) (\(surah.translatedNameEnglish)) is Surah \(id) of the Noble Quran, beginning on Mushaf page \(page) in Juz \(juz) and spanning \(verses) verses."
    }
}

// MARK: - Learn About Surah Sheet

public struct CollectionSurahInfoSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let surah: SurahMeta

    /// `onOpenInMushaf` is accepted for existing callers; the sheet has no reader button, as in `SurahOptionsSheet.tsx`.
    public init(surah: SurahMeta, onOpenInMushaf _: ((VerseKey) -> Void)? = nil) {
        self.surah = surah
    }

    public var body: some View {
        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            fixedHeightFraction: 0.78
        ) {
            VStack(spacing: 0) {
                titleBar
                ScrollView(showsIndicators: false) {
                    SurahInfoArticleView(surah: surah)
                        .padding(.horizontal, BayaanScale.ms(20))
                        .padding(.top, BayaanScale.ms(8))
                        .padding(.bottom, BayaanScale.ms(40))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_surah_info_sheet")
    }

    private var titleBar: some View {
        HStack(spacing: BayaanScale.ms(12)) {
            Text(verbatim: Self.title(for: surah, language: language))
                .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                .foregroundStyle(theme.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            closeButton
        }
        .padding(.horizontal, BayaanScale.ms(20))
        .padding(.vertical, BayaanScale.ms(14))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.text.opacity(0.06))
                .frame(height: 1)
        }
    }

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: BayaanScale.ms(13), weight: .semibold))
                .foregroundStyle(theme.textSecondary)
                .frame(width: BayaanScale.ms(30), height: BayaanScale.ms(30))
                .background(theme.text.opacity(0.08), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            CollectionCategoryKind.tOpt(nil, "common:actions.close", language: language, en: "Close", ar: "إغلاق")
        )
    }

    nonisolated static func title(for surah: SurahMeta, language: LanguageCode) -> String {
        BayaanPlayerStudyL10n.tWith(
            "sheets:options.aboutSurah",
            params: [TranslationParam(key: "surah", value: M5Formatting.surahDisplayName(surah, language: language))],
            language: language,
            en: "About {{surah}}",
            ar: "عن سورة {{surah}}"
        )
    }
}
// @ai-end
