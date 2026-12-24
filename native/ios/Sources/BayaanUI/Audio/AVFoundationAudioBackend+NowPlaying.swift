import AVFoundation
import BayaanCoreModels
import Foundation
import MediaPlayer

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

extension AVFoundationAudioBackend {
    // MARK: - MPNowPlayingInfoCenter & MPRemoteCommandCenter Parity

    func publishNowPlaying(metadata: LockScreenMetadata, capabilities: RemoteCapabilities) {
        nowPlayingGeneration &+= 1
        let generation = nowPlayingGeneration
        artworkTask?.cancel()
        artworkTask = nil

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: metadata.title,
            MPMediaItemPropertyArtist: metadata.artist,
            MPMediaItemPropertyAlbumTitle: metadata.album,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(metadata.positionMs) / 1000.0,
            MPNowPlayingInfoPropertyPlaybackRate: metadata.isPlaying ? Double(metadata.playbackRate) : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(metadata.playbackRate),
        ]
        if metadata.durationMs > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = Double(metadata.durationMs) / 1000.0
        }
        if #available(iOS 17.0, macOS 14.0, *) {
            info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue
        }

        if let cachedArtwork = resolveImmediateArtwork(for: metadata) {
            info[MPMediaItemPropertyArtwork] = cachedArtwork
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        applyRemoteCommandState(metadata: metadata, capabilities: capabilities)

        // Load remote or uncached bundled artwork asynchronously, updating ONLY if generation still matches.
        if info[MPMediaItemPropertyArtwork] == nil,
           let artworkUrl = metadata.artworkUrl,
           isLoadableArtworkURL(artworkUrl) {
            let cacheKey = artworkUrl as NSString
            artworkTask = Task { @MainActor [weak self] in
                guard let self else { return }
                let loaded = await self.loadArtworkAsync(urlString: artworkUrl)
                guard !Task.isCancelled, self.nowPlayingGeneration == generation, let artwork = loaded else {
                    return
                }
                self.artworkCache.setObject(artwork, forKey: cacheKey)
                var updated = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? info
                updated[MPMediaItemPropertyArtwork] = artwork
                MPNowPlayingInfoCenter.default().nowPlayingInfo = updated
            }
        }
    }

    func applyRemoteCommandState(metadata: LockScreenMetadata, capabilities: RemoteCapabilities) {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = capabilities.canPlay
        center.pauseCommand.isEnabled = capabilities.canPause
        center.changePlaybackPositionCommand.isEnabled = capabilities.canSeek
        if !carMode {
            let expectedRates = BayaanPlaybackConstants.playbackSpeeds.map { NSNumber(value: $0) }
            if center.changePlaybackRateCommand.supportedPlaybackRates != expectedRates {
                center.changePlaybackRateCommand.supportedPlaybackRates = expectedRates
            }
        }
        center.changePlaybackRateCommand.isEnabled = (metadata.source == .main || metadata.source == .mushaf)

        let mpRepeat: MPRepeatType = switch currentRepeatMode {
        case .off, .ayahRange: .off
        case .one: .one
        case .all: .all
        }
        center.changeRepeatModeCommand.currentRepeatType = mpRepeat
        center.changeRepeatModeCommand.isEnabled = (metadata.source == .main)

        // Per `audio_contract_reference.json`:
        // - Main (phone): show ±10s seek forward/backward when `canSeek && !carMode`
        // - Main (carMode), Mushaf, Adhkar: hide ±10s seek buttons
        let showSeekButtons = capabilities.canSeek && metadata.source == .main && !carMode
        center.skipForwardCommand.isEnabled = showSeekButtons
        center.skipBackwardCommand.isEnabled = showSeekButtons

        // Per `audio_contract_reference.json` (`LockScreenService.ts` + `MediaController.swift` patch):
        // - In CarPlay (`carMode == true`): detach backend's `nextTrackCommand`/`previousTrackCommand`
        //   targets so CarPlay owns them exclusively (zero double-skip), while STILL keeping
        //   `isEnabled` synchronized with Rust's authoritative `capabilities` across Main, Mushaf,
        //   and Adhkar (`MAJOR-5`).
        // - In Adhkar Play-All (non-CarPlay): attach targets and apply explicit Rust `adhkarTrackControls`.
        // - In Adhkar single-dhikr (non-CarPlay): detach targets and disable next/previous.
        if carMode {
            detachTrackCommandTargets()
            switch metadata.source {
            case .main, .mushaf, .adhkar:
                center.nextTrackCommand.isEnabled = capabilities.canNext
                center.previousTrackCommand.isEnabled = capabilities.canPrevious
            case .ambient:
                break
            }
            return
        }

        switch metadata.source {
        case .adhkar:
            if let controls = adhkarTrackControls {
                attachTrackCommandTargetsIfNeeded()
                center.nextTrackCommand.isEnabled = controls.next
                center.previousTrackCommand.isEnabled = controls.previous
            } else {
                detachTrackCommandTargets()
                center.nextTrackCommand.isEnabled = false
                center.previousTrackCommand.isEnabled = false
            }
        case .main, .mushaf:
            attachTrackCommandTargetsIfNeeded()
            center.nextTrackCommand.isEnabled = capabilities.canNext
            center.previousTrackCommand.isEnabled = capabilities.canPrevious
        case .ambient:
            break
        }
    }

    /// Rejects bare drawable names, `data:` URIs, and empty strings (`audio_contract_reference.json:631`).
    private func isLoadableArtworkURL(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.hasPrefix("https://") || lower.hasPrefix("http://") || lower.hasPrefix("file://")
    }

    private func resolveImmediateArtwork(for metadata: LockScreenMetadata) -> MPMediaItemArtwork? {
        if let rawUrl = metadata.artworkUrl,
           let cached = artworkCache.object(forKey: rawUrl as NSString) {
            return cached
        }
        if metadata.source == .adhkar {
            if let img = BayaanAssetResolver.shared.adhkarImage(named: metadata.album, maxPixelSize: 360) {
                let art = Self.makeMediaItemArtwork(img)
                artworkCache.setObject(art, forKey: "adhkar:\(metadata.album)" as NSString)
                return art
            }
        } else if let img = BayaanAssetResolver.shared.cachedReciterPortrait(name: metadata.artist, maxPixelSize: 360) {
            let art = Self.makeMediaItemArtwork(img)
            artworkCache.setObject(art, forKey: "reciter:\(metadata.artist)" as NSString)
            return art
        }
        return nil
    }

    private func loadArtworkAsync(urlString: String) async -> MPMediaItemArtwork? {
        guard let url = URL(string: urlString) else { return nil }
        let data: Data? = await Task.detached(priority: .utility) {
            if url.isFileURL {
                return try? Data(contentsOf: url)
            }
            var req = URLRequest(url: url)
            req.timeoutInterval = 8
            return (try? await URLSession.shared.data(for: req))?.0
        }.value
        guard let data else { return nil }
        #if os(iOS)
        guard let image = UIImage(data: data) else { return nil }
        return Self.makeMediaItemArtwork(image)
        #elseif os(macOS)
        guard let image = NSImage(data: data) else { return nil }
        return Self.makeMediaItemArtwork(image)
        #endif
    }

    /// Constructed in a `nonisolated` context so Swift 6 NEVER infers `@MainActor` isolation on
    /// `MPMediaItemArtwork`'s `requestHandler` (which MediaPlayer invokes on its internal background
    /// `*/accessQueue` when serializing Now Playing info to MediaRemote).
    private nonisolated static func makeMediaItemArtwork(_ image: BayaanPlatformImage) -> MPMediaItemArtwork {
        #if os(iOS)
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        #elseif os(macOS)
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        #endif
    }
}
