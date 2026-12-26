import AVFoundation
import Foundation

// MARK: - Dual-Player Gapless Crossfade Pair (Bundled MP3 Streaming)

/// Streams a bundled ambient MP3 seamlessly using a dual-`AVAudioPlayer` crossfade pair
/// (`audio_contract_reference.json` `dual_player_gapless_crossfade`: `CROSSFADE_WINDOW_S = 3.0`,
/// `CROSSFADE_DURATION_MS = 2500`, `PRE_BUFFER_TIME_S = 6.0`) to eliminate MP3 encoder padding clicks
/// while keeping RAM footprint minimal.
@MainActor
final class SeamlessAmbientLoopPlayer {
    static let preBufferSeconds: TimeInterval = 6.0
    static let crossfadeWindowSeconds: TimeInterval = 3.0
    static let crossfadeDurationSeconds: TimeInterval = 2.5

    let url: URL
    private var primary: AVAudioPlayer
    private var standby: AVAudioPlayer
    private var isCrossfading = false
    private var crossfadeStartTime: TimeInterval = 0
    private(set) var targetGain: Float = 0

    init?(url: URL) {
        guard let p1 = try? AVAudioPlayer(contentsOf: url),
              let p2 = try? AVAudioPlayer(contentsOf: url)
        else {
            return nil
        }
        self.url = url
        self.primary = p1
        self.standby = p2
        // Short assets (< 8s) use native looping directly; full bundled loops (~45-60s) crossfade.
        let useNativeLoop = p1.duration < 8.0
        p1.numberOfLoops = useNativeLoop ? -1 : 0
        p2.numberOfLoops = useNativeLoop ? -1 : 0
        p1.volume = 0
        p2.volume = 0
        p1.prepareToPlay()
        p2.prepareToPlay()
    }

    var isPlaying: Bool {
        primary.isPlaying || standby.isPlaying
    }

    func update(targetGain: Float) {
        self.targetGain = min(1.0, max(0.0, targetGain))
        if self.targetGain <= 0.0001 {
            pause()
            return
        }
        if !primary.isPlaying && !standby.isPlaying {
            isCrossfading = false
            primary.volume = self.targetGain
            primary.play()
        } else if !isCrossfading {
            primary.volume = self.targetGain
        }
    }

    /// When `tickCrossfade()` next has something to do, or nil while silent. Fifty milliseconds only while
    /// two copies of the sound overlap; otherwise a look now and then finds one that something stopped.
    var nextTickDelay: TimeInterval? {
        guard targetGain > 0.0001 else { return nil }
        guard primary.numberOfLoops == 0, primary.duration >= 8.0 else { return Self.longestTickDelay }
        guard primary.isPlaying, !isCrossfading else { return Self.crossfadeTickDelay }
        return Self.tickDelay(remaining: primary.duration - primary.currentTime)
    }

    /// Ends in time for the overlap at the end of the sound.
    static func tickDelay(remaining: TimeInterval) -> TimeInterval {
        min(longestTickDelay, max(crossfadeTickDelay, remaining - crossfadeWindowSeconds))
    }

    static let crossfadeTickDelay: TimeInterval = 0.05
    static let longestTickDelay: TimeInterval = 1

    func tickCrossfade() {
        guard targetGain > 0.0001 else { return }
        // Short loop fallback handled natively by AVAudioPlayer.numberOfLoops = -1
        guard primary.numberOfLoops == 0, primary.duration >= 8.0 else {
            primary.volume = targetGain
            if !primary.isPlaying {
                primary.play()
            }
            return
        }

        // Safety net: if primary finished without crossfade completing, swap immediately.
        if !primary.isPlaying {
            if !standby.isPlaying {
                standby.currentTime = 0
                standby.volume = targetGain
                standby.play()
            } else {
                standby.volume = targetGain
            }
            swap(&primary, &standby)
            standby.stop()
            standby.currentTime = 0
            standby.prepareToPlay()
            isCrossfading = false
            return
        }

        let remaining = primary.duration - primary.currentTime
        if !isCrossfading {
            if remaining <= Self.preBufferSeconds && !standby.isPlaying {
                standby.currentTime = 0
                standby.prepareToPlay()
            }
            if remaining <= Self.crossfadeWindowSeconds {
                isCrossfading = true
                crossfadeStartTime = Date().timeIntervalSinceReferenceDate
                standby.currentTime = 0
                standby.volume = 0
                standby.play()
            }
        } else {
            let elapsed = Date().timeIntervalSinceReferenceDate - crossfadeStartTime
            let progress = min(1.0, max(0.0, elapsed / Self.crossfadeDurationSeconds))
            let fadeIn = Float(progress)
            let fadeOut = Float(1.0 - progress)
            primary.volume = targetGain * fadeOut
            standby.volume = targetGain * fadeIn

            if progress >= 1.0 {
                primary.stop()
                primary.currentTime = 0
                primary.volume = 0
                primary.prepareToPlay()
                swap(&primary, &standby)
                primary.volume = targetGain
                isCrossfading = false
            }
        }
    }

    /// Clears `targetGain` too: `tickCrossfade()` runs for every cached loop while any sound plays,
    /// and restarts a silent one that still has a gain.
    func pause() {
        targetGain = 0
        primary.pause()
        standby.pause()
        primary.volume = 0
        standby.volume = 0
        isCrossfading = false
    }

    func stop() {
        targetGain = 0
        primary.stop()
        standby.stop()
        primary.currentTime = 0
        standby.currentTime = 0
        primary.volume = 0
        standby.volume = 0
        isCrossfading = false
    }
}
