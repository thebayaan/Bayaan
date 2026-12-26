import BayaanCoreModels

extension SearchHit {
    /// The hit as a reader result row shows it: `verseSnippet` in place of a long ayah, so the matched
    /// words are in sight, with `ellipsis` at each cut side. The match spans move with their words; one
    /// left outside stays in the list, so the match count holds, and marks no word.
    func cutToSnippet(ellipsis: String) -> SearchHit {
        let snippet = verseSnippet
        guard snippet.cutStart || snippet.cutEnd else { return self }
        let shownWords = snippet.text.split(whereSeparator: \.isWhitespace).count
        // Words left out before the snippet: the first match is always inside it.
        var dropped = 0
        if let whole = matchedPositions.first(where: { $0 >= 1 }), let shown = snippet.matchedPositions.first {
            dropped = Int(whole) - Int(shown)
        }
        // The leading ellipsis is a word of its own.
        let lead = snippet.cutStart ? 1 : 0
        let spans = matches.map { span -> SearchMatchSpanModel in
            let first = max(1, Int(span.position) - dropped)
            let last = min(shownWords, Int(span.position) + max(1, Int(span.length)) - 1 - dropped)
            guard first <= last else { return SearchMatchSpanModel(position: .max, length: 1) }
            return SearchMatchSpanModel(position: UInt16(first + lead), length: UInt16(last - first + 1))
        }
        let parts = [snippet.cutStart ? ellipsis : nil, snippet.text, snippet.cutEnd ? ellipsis : nil]
        return SearchHit(
            verseKey: verseKey,
            arabicSnippet: parts.compactMap { $0 }.joined(separator: " "),
            translationSnippet: translationSnippet,
            pageNumber: pageNumber,
            score: score,
            matches: spans
        )
    }
}
