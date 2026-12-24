import BayaanCoreModels
import Foundation
#if os(iOS) && canImport(Intents)
import Intents
#if targetEnvironment(simulator)
import MachO
#endif
#endif

// MARK: - Siri INPlayMediaIntentHandler (`CarSiri.swift` 1:1 Backed by Rust `carVoiceSearch`)

#if os(iOS) && canImport(Intents)
/// Handles CarPlay & Siri "Hey Siri, play Surah Al-Kahf on Bayaan" intents by delegating
/// query resolution, alias matching (`loved`/`downloads`/`uploads`), and reciter ranking
/// strictly to Wave 2 Rust `engine.carVoiceSearch(...)`.
public final class BayaanCarSiriHandler: NSObject, INPlayMediaIntentHandling, @unchecked Sendable {
    public static let shared = BayaanCarSiriHandler()

    @MainActor private static var lastDonatedKey: String = ""

    /// Safe entitlement check matching `CarSiri.swift`: verifies `INPlayMediaIntent` in
    /// `Info.plist` and `com.apple.developer.siri` in the embedded provisioning profile when
    /// present so unentitled dev builds never crash when mounting `CPAssistantCellConfiguration`.
    public static var isSiriEnabled: Bool {
        let intents = Bundle.main.object(forInfoDictionaryKey: "INIntentsSupported") as? [String] ?? []
        guard intents.contains("INPlayMediaIntent") else { return false }
        #if targetEnvironment(simulator)
        return simulatorBinaryHasSiriEntitlement()
        #else
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let raw = String(data: data, encoding: .isoLatin1)
        else {
            return true
        }
        return raw.contains("com.apple.developer.siri")
        #endif
    }

    #if targetEnvironment(simulator)
    private static func simulatorBinaryHasSiriEntitlement() -> Bool {
        guard let header = _dyld_get_image_header(0) else { return false }
        var size: UInt = 0
        guard let ptr = getsectiondata(
            UnsafeRawPointer(header).assumingMemoryBound(to: mach_header_64.self),
            "__TEXT",
            "__entitlements",
            &size
        ), size > 0 else {
            return false
        }
        let data = Data(bytes: ptr, count: Int(size))
        guard let xml = String(data: data, encoding: .utf8) else { return false }
        return xml.contains("com.apple.developer.siri")
    }
    #endif

    @MainActor
    public static func donateVocabulary(from snapshot: CarSnapshotModel) {
        guard isSiriEnabled, let voice = snapshot.voiceSearch else { return }
        let key = BayaanCarSnapshotController.vocabularyKey(voice)
        guard key != lastDonatedKey else { return }
        lastDonatedKey = key

        if !voice.reciterVocabulary.isEmpty {
            INVocabulary.shared().setVocabularyStrings(
                NSOrderedSet(array: voice.reciterVocabulary),
                of: .mediaMusicArtistName
            )
        }
        if !voice.playlistVocabulary.isEmpty {
            INVocabulary.shared().setVocabularyStrings(
                NSOrderedSet(array: voice.playlistVocabulary),
                of: .mediaPlaylistTitle
            )
        }
        let context = INMediaUserContext()
        context.numberOfLibraryItems = snapshot.surahs.count
        context.becomeCurrent()
    }

    public func resolveMediaItems(
        for intent: INPlayMediaIntent,
        with completion: @escaping ([INPlayMediaMediaItemResolutionResult]) -> Void
    ) {
        let search = intent.mediaSearch
        let query = search?.mediaName ?? intent.mediaContainer?.title
        let artistHint = search?.artistName
        let wantsPlaylist = search?.mediaType == .playlist || intent.mediaContainer?.type == .playlist
        let shuffle = intent.playShuffled ?? false
        nonisolated(unsafe) let reply = completion

        Task { @MainActor in
            guard let controller = BayaanCarSnapshotController.shared else {
                reply([.unsupported(forReason: .serviceUnavailable)])
                return
            }
            let matches = controller.voiceSearch(
                query: query,
                artistHint: artistHint,
                wantsPlaylist: wantsPlaylist,
                shuffle: shuffle,
                maxResults: 5
            )
            guard !matches.isEmpty else {
                reply([.unsupported()])
                return
            }

            let items: [INMediaItem] = matches.map { match in
                let type: INMediaItemType = match.kind == .playlist ? .playlist : .song
                return INMediaItem(
                    identifier: Self.encodeMatchIdentifier(match),
                    title: match.title,
                    type: type,
                    artwork: nil,
                    artist: match.artist
                )
            }
            reply(INPlayMediaMediaItemResolutionResult.successes(with: items))
        }
    }

    public func handle(
        intent: INPlayMediaIntent,
        completion: @escaping (INPlayMediaIntentResponse) -> Void
    ) {
        let firstIdentifier = intent.mediaItems?.first?.identifier
        let search = intent.mediaSearch
        let query = search?.mediaName ?? intent.mediaContainer?.title
        let artistHint = search?.artistName
        let wantsPlaylist = search?.mediaType == .playlist
        let shuffle = intent.playShuffled ?? false
        nonisolated(unsafe) let reply = completion

        Task { @MainActor in
            guard let controller = BayaanCarSnapshotController.shared else {
                reply(INPlayMediaIntentResponse(code: .failureRequiringAppLaunch, userActivity: nil))
                return
            }

            if let firstIdentifier,
               let request = Self.decodePlayRequest(from: firstIdentifier)
            {
                controller.execute(playRequest: request)
                reply(INPlayMediaIntentResponse(code: .success, userActivity: nil))
                return
            }

            let matches = controller.voiceSearch(
                query: query,
                artistHint: artistHint,
                wantsPlaylist: wantsPlaylist,
                shuffle: shuffle,
                maxResults: 1
            )
            if let top = matches.first {
                controller.execute(playRequest: top.request)
                reply(INPlayMediaIntentResponse(code: .success, userActivity: nil))
            } else {
                controller.execute(playRequest: .resume(recitationId: nil))
                reply(INPlayMediaIntentResponse(code: .success, userActivity: nil))
            }
        }
    }

    private static func encodeMatchIdentifier(_ match: CarVoiceMatchModel) -> String {
        guard let data = try? JSONEncoder().encode(match.request),
              let b64 = String(data: data.base64EncodedData(), encoding: .utf8)
        else { return match.identifier }
        return "bayaan.req.\(b64)"
    }

    private static func decodePlayRequest(from identifier: String) -> CarPlayRequestModel? {
        guard identifier.hasPrefix("bayaan.req.") else { return nil }
        let b64 = String(identifier.dropFirst("bayaan.req.".count))
        guard let data = Data(base64Encoded: b64) else { return nil }
        return try? JSONDecoder().decode(CarPlayRequestModel.self, from: data)
    }
}
#endif
