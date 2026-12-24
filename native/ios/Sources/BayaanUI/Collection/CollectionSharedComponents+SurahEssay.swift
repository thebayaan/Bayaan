// @ai-generated
import Foundation

/// A run of text with one style in a surah article.
struct SurahEssaySpan: Hashable, Sendable {
    var text: String
    var isItalic = false
    var isBold = false
    var isLink = false
}

/// One heading, paragraph or list item of a surah article.
struct SurahEssayBlock: Hashable, Sendable {
    var isHeading = false
    /// `"1."` or `"•"` on the first paragraph of a list item.
    var marker: String?
    var listDepth = 0
    var spans: [SurahEssaySpan] = []

    var text: String { spans.map(\.text).joined() }
}

/// Reads the HTML of `data/surahInfo.json`. It keeps list numbers, italics, bold and links,
/// which the plain-text `TafseerTextFormatter` drops.
struct SurahEssayParser {
    private struct ListLevel {
        let isOrdered: Bool
        var count = 0
    }

    private var blocks: [SurahEssayBlock] = []
    private var current = SurahEssayBlock()
    private var lists: [ListLevel] = []
    private var italicDepth = 0
    private var boldDepth = 0
    private var linkDepth = 0

    static func parse(_ html: String) -> [SurahEssayBlock] {
        var parser = SurahEssayParser()
        var rest = Substring(html)
        while let open = rest.firstIndex(of: "<"),
              let close = rest[open...].firstIndex(of: ">")
        {
            parser.append(rest[..<open])
            parser.handleTag(rest[rest.index(after: open) ..< close])
            rest = rest[rest.index(after: close)...]
        }
        parser.append(rest)
        parser.endBlock()
        return parser.blocks
    }

    private mutating func handleTag(_ tag: Substring) {
        let isClosing = tag.hasPrefix("/")
        let name = tag.drop { $0 == "/" }.prefix { $0.isLetter || $0.isNumber }.lowercased()
        let step = isClosing ? -1 : 1
        switch name {
        case "em", "i":
            italicDepth = max(0, italicDepth + step)
        case "strong", "b":
            boldDepth = max(0, boldDepth + step)
        case "a":
            linkDepth = max(0, linkDepth + step)
        case "h1", "h2", "h3", "h4", "h5", "h6":
            endBlock()
            current.isHeading = !isClosing
        case "ol", "ul":
            endBlock()
            if isClosing {
                _ = lists.popLast()
            } else {
                lists.append(ListLevel(isOrdered: name == "ol"))
            }
        case "li":
            endBlock()
            current.marker = isClosing ? nil : nextMarker()
        case "p", "div", "br", "blockquote":
            endBlock()
        default:
            break
        }
    }

    private mutating func nextMarker() -> String {
        guard let last = lists.indices.last, lists[last].isOrdered else { return "•" }
        lists[last].count += 1
        return "\(lists[last].count)."
    }

    private mutating func append(_ raw: Substring) {
        var text = ""
        var endsWithSpace = current.spans.last.map { $0.text.hasSuffix(" ") } ?? true
        for character in Self.decodeEntities(raw) {
            if !character.isWhitespace {
                text.append(character)
                endsWithSpace = false
            } else if !endsWithSpace {
                text.append(" ")
                endsWithSpace = true
            }
        }
        guard !text.isEmpty else { return }
        current.spans.append(
            SurahEssaySpan(
                text: text,
                isItalic: italicDepth > 0,
                isBold: boldDepth > 0,
                isLink: linkDepth > 0
            )
        )
    }

    /// An empty block is not added, so the marker of `<li><p>` waits for the paragraph's text.
    private mutating func endBlock() {
        while let last = current.spans.last, last.text.hasSuffix(" ") {
            current.spans.removeLast()
            if last.text.count > 1 {
                var trimmed = last
                trimmed.text.removeLast()
                current.spans.append(trimmed)
            }
        }
        guard !current.spans.isEmpty else { return }
        current.listDepth = lists.count
        blocks.append(current)
        current = SurahEssayBlock()
    }

    private static func decodeEntities(_ raw: Substring) -> String {
        guard raw.contains("&") else { return String(raw) }
        return raw
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
