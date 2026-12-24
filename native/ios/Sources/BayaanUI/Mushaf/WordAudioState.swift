import BayaanCoreModels

/// What the Play button of a word shows (`hooks/useWordAudio.ts`, `WordAudioState`).
public enum WordAudioPhase: Hashable, Sendable {
    case idle
    case loading
    case playing
    case failed

    /// A tap stops the clip in these phases; in the others it plays it.
    public var isActive: Bool {
        self == .loading || self == .playing
    }
}

/// The word whose clip the player holds, and its phase. Every other word is idle.
public struct WordAudioState: Hashable, Sendable {
    public var verseKey: VerseKey?
    public var position: UInt16 = 0
    public var phase: WordAudioPhase = .idle

    public init(verseKey: VerseKey? = nil, position: UInt16 = 0, phase: WordAudioPhase = .idle) {
        self.verseKey = verseKey
        self.position = position
        self.phase = phase
    }

    public func phase(verseKey: VerseKey, position: UInt16) -> WordAudioPhase {
        verseKey == self.verseKey && position == self.position ? phase : .idle
    }
}
