import BayaanCoreModels

/// What the reader marks while it follows a recitation (`useRecitationLineHighlights.ts`,
/// `usePlaybackBand`). All of it ends with the take; only the mistake marks stay.
enum RecitationFollow {
    /// The word heard last. The aligner's `.current` is the word expected next, or one only partly
    /// heard, so this is the last word judged before it.
    static func lastHeardWord(in words: [HifzWordState]) -> HifzWordState? {
        let end = words.lastIndex { $0.status == .current } ?? words.endIndex
        return words[..<end].last { word in
            switch word.status {
            case .revealed, .mistake, .skipped: true
            case .pending, .current: false
            }
        }
    }

    /// The Hafs verse being recited: that of the word heard last, and of the last word revealed when
    /// the passage has just moved on. `nil` with no take, and until the take has found its place.
    static func recitedVerse(
        words: [HifzWordState],
        revealedThrough: HifzRevealedThrough?,
        attempted: Int,
        isLocked: Bool,
        isTakeActive: Bool
    ) -> VerseKey? {
        guard isTakeActive, isLocked, revealedThrough != nil || attempted > 0 else { return nil }
        if let heard = lastHeardWord(in: words) {
            return VerseKey(surah: heard.surah, ayah: heard.ayah)
        }
        return revealedThrough.map { VerseKey(surah: $0.surah, ayah: $0.ayah) }
    }

    /// The word layer of the page, keyed `"S:A:W"` (1-based). `.current` here is the box on the word
    /// heard last; the words of the recited verse have its band instead of their own tint.
    static func wordStatuses(
        words: [HifzWordState],
        recitedVerse: VerseKey?,
        isLocked: Bool,
        isTakeActive: Bool,
        checksMistakes: Bool
    ) -> [String: HifzWordStatus] {
        guard isTakeActive, isLocked else { return [:] }
        var statuses: [String: HifzWordStatus] = [:]
        statuses.reserveCapacity(words.count)
        for word in words {
            switch word.status {
            case .pending, .current:
                continue
            case .mistake, .skipped:
                if !checksMistakes { continue }
            case .revealed:
                if word.surah == recitedVerse?.surah && word.ayah == recitedVerse?.ayah { continue }
            }
            statuses[key(of: word)] = word.status
        }
        if let heard = lastHeardWord(in: words) {
            statuses[key(of: heard)] = .current
        }
        return statuses
    }

    private static func key(of word: HifzWordState) -> String {
        "\(word.surah):\(word.ayah):\(word.wordPosition1Based)"
    }
}

extension MushafVerseBands {
    /// While a take runs the band is on the verse being recited, in the player's place.
    func reciting(_ verse: VerseKey?) -> MushafVerseBands {
        guard let verse else { return self }
        var bands = self
        bands.playing = MushafVerseBand(verseKeys: [verse])
        return bands
    }
}
