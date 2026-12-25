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
    /// - Parameters:
    ///   - summaryAyahs: the verses of the whole take. A verse recited keeps its tint after the take has
    ///     moved on to another passage, or back to before it (`recitedVerseKeys` in RN).
    ///   - hidesText: the text is hidden until recited. A tinted word is drawn, so the earlier verses
    ///     are then tinted no further than `revealedThrough`.
    static func wordStatuses(
        words: [HifzWordState],
        recitedVerse: VerseKey?,
        isLocked: Bool,
        isTakeActive: Bool,
        checksMistakes: Bool,
        summaryAyahs: [HifzAyahSummary] = [],
        hidesText: Bool = false,
        revealedThrough: HifzRevealedThrough? = nil
    ) -> [String: HifzWordStatus] {
        guard isTakeActive else { return [:] }
        var statuses: [String: HifzWordStatus] = [:]
        for position in recitedPositions(summaryAyahs, except: recitedVerse) {
            if hidesText, revealedThrough?.reveals(
                surah: position.surah, ayah: position.ayah, position1Based: position.word
            ) != true {
                continue
            }
            statuses["\(position.surah):\(position.ayah):\(position.word)"] = .revealed
        }
        // Until the take has found its place, the words of the passage are a guess.
        guard isLocked else { return statuses }
        for word in words {
            switch word.status {
            case .pending, .current:
                continue
            case .mistake, .skipped:
                if !checksMistakes { continue }
            case .revealed:
                if word.surah == recitedVerse?.surah && word.ayah == recitedVerse?.ayah { continue }
            }
            // Two words the recogniser hears can share one mushaf position: the one marked keeps its tint.
            let wordKey = key(of: word)
            if word.status == .revealed, statuses[wordKey] == .mistake || statuses[wordKey] == .skipped { continue }
            statuses[wordKey] = word.status
        }
        if let heard = lastHeardWord(in: words) {
            statuses[key(of: heard)] = .current
        }
        return statuses
    }

    /// Every word of the verses recited in the take, but those of `recitedVerse`, which has the band.
    private static func recitedPositions(
        _ ayahs: [HifzAyahSummary],
        except recitedVerse: VerseKey?
    ) -> [(surah: UInt16, ayah: UInt16, word: UInt16)] {
        var positions: [(surah: UInt16, ayah: UInt16, word: UInt16)] = []
        for ayah in ayahs {
            // A verse of skipped words only was not recited.
            guard ayah.words > 0, ayah.correct + ayah.peeked > 0,
                  VerseKey(surah: ayah.surah, ayah: ayah.ayah) != recitedVerse
            else { continue }
            for word in 1...ayah.words {
                positions.append((ayah.surah, ayah.ayah, UInt16(clamping: word)))
            }
        }
        return positions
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
