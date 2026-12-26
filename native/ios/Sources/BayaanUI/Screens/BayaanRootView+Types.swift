import BayaanCoreModels
import SwiftUI

/// Top-level Bayaan 4.0 tab destinations inside a single root `TabView` (eliminates RN #517).
public enum BayaanTab: Hashable, Sendable {
    case home
    case mushaf
    case surahs
    case search
    case hifz
    case collection
    case adhkar
    case settings
}

enum BayaanHomeNavigationRoute: Hashable {
    case browseAllReciters(String?, zoomSourceID: String? = nil)
    case reciterDetail(
        CatalogReciter,
        initialRewayatId: String?,
        initialSurahId: UInt16?,
        initialTimestampSec: Int?,
        isNotFoundSlug: Bool,
        zoomSourceID: String? = nil,
        navigationNonce: Int = 0
    )
    case adhkar(categoryId: String?, dhikrId: String?, openSaved: Bool, zoomSourceID: String? = nil, navigationNonce: Int = 0, focusesDhikrInList: Bool = false)
    case userPlaylist(String, zoomSourceID: String? = nil)
    case systemPlaylist(SystemPlaylistLocalizedMetaModel, zoomSourceID: String? = nil)
    case browseAllSurahs(zoomSourceID: String? = nil)

    var legacyBackIcon: LegacyBackIcon {
        if case .adhkar = self { return .chevron }
        return .arrow
    }

    var zoomSourceID: String? {
        switch self {
        case let .browseAllReciters(_, id): return id
        case let .reciterDetail(_, _, _, _, _, id, _): return id
        case let .adhkar(_, _, _, id, _, _): return id
        case let .userPlaylist(_, id): return id
        case let .systemPlaylist(_, id): return id
        case let .browseAllSurahs(id): return id
        }
    }

    var isAdhkarHub: Bool {
        if case .adhkar(.none, .none, false, _, _, _) = self { return true }
        return false
    }
}

@MainActor
@Observable
final class RootAdhkarHubSignal {
    var popToken: Int = 0
}

/// A pushed destination is only sure to follow a value that a `body` of its own reads.
struct RootAdhkarHubReader<Content: View>: View {
    let signal: RootAdhkarHubSignal
    @ViewBuilder let content: (Int) -> Content

    var body: some View {
        content(signal.popToken)
    }
}

/// A reciter profile pushed, or presented, over the tab on show.
struct ReciterPush: Hashable, Identifiable {
    let reciter: CatalogReciter
    let found: Bool
    var id: String { reciter.id }
}

private struct BayaanPageUnseenKey: EnvironmentKey {
    static let defaultValue = false
}

private struct BayaanPlayerParkedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True while the closed full player stays mounted out of sight.
    var bayaanPlayerIsParked: Bool {
        get { self[BayaanPlayerParkedKey.self] }
        set { self[BayaanPlayerParkedKey.self] = newValue }
    }

    /// True for a page that nobody can see although it stays in the window: behind the full player, in the
    /// parked player, or with the app in the background. Endless animations rest there, as RN's do on a
    /// screen without focus (`useScreenFocusEffect.ts`).
    var bayaanPageIsUnseen: Bool {
        get { self[BayaanPageUnseenKey.self] }
        set { self[BayaanPageUnseenKey.self] = newValue }
    }
}

// MARK: - AppleZoom Environment & iOS 18+ Matched Transition Helpers

private struct BayaanZoomNamespaceKey: EnvironmentKey {
    static var defaultValue: Namespace.ID? { nil }
}

public extension EnvironmentValues {
    var bayaanZoomNamespace: Namespace.ID? {
        get { self[BayaanZoomNamespaceKey.self] }
        set { self[BayaanZoomNamespaceKey.self] = newValue }
    }
}

public extension View {
    /// Marks a card/tile as an iOS 18+ AppleZoom matched transition source when a `sourceID` and `namespace` are provided.
    @ViewBuilder
    func bayaanZoomSource(
        id: String?,
        in namespace: Namespace.ID?,
        cornerRadius: CGFloat? = nil
    ) -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *), let id, let namespace {
            if let cornerRadius {
                self.matchedTransitionSource(id: id, in: namespace) { config in
                    config.clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                }
            } else {
                self.matchedTransitionSource(id: id, in: namespace)
            }
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Applies an iOS 18+ native `.navigationTransition(.zoom(...))` pop-out transition when `sourceID` and `namespace` are provided.
    @ViewBuilder
    func bayaanZoomDestination(
        sourceID: String?,
        in namespace: Namespace.ID?
    ) -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *), let sourceID, let namespace {
            self.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            self
        }
        #else
        self
        #endif
    }
}

// MARK: - Shared Localization Helper (Rust i18n + Verified Arabic/English Fallbacks)

internal enum BayaanLocalizedText {
    static func t(
        _ engine: (any BayaanEngineProtocol)?,
        _ key: String,
        language: LanguageCode,
        en: String,
        ar: String
    ) -> String {
        if let engine, engine.currentLanguage() == language {
            let value = engine.translate(key)
            if !isMissing(value, key: key) {
                return value
            }
        }
        return language == .ar ? ar : en
    }

    static func tWith(
        _ engine: (any BayaanEngineProtocol)?,
        _ key: String,
        params: [TranslationParam],
        language: LanguageCode,
        en: String,
        ar: String
    ) -> String {
        if let engine, engine.currentLanguage() == language {
            let value = engine.translateWith(key: key, params: params)
            if !isMissing(value, key: key) {
                return value
            }
        }
        return language == .ar ? ar : en
    }

    static func tPlural(
        _ engine: (any BayaanEngineProtocol)?,
        _ key: String,
        count: Int64,
        params: [TranslationParam] = [],
        language: LanguageCode,
        en: String,
        ar: String
    ) -> String {
        if let engine, engine.currentLanguage() == language {
            let value = engine.translatePlural(key: key, count: count, params: params)
            if !isMissing(value, key: key) {
                return value
            }
        }
        return language == .ar ? ar : en
    }

    private static func isMissing(_ value: String, key: String) -> Bool {
        if value.isEmpty || value == key { return true }
        if value.contains(":") && value.contains(".") && !value.contains(" ") { return true }
        if !value.contains(" ") && value.contains(".") && key.hasSuffix(value) { return true }
        return false
    }
}

/// Clean integration slots enabling `@native-integrator` to plug in full-parity
/// Reciters, Hifz, Uploads, Collection, and ShareCard screens
/// without editing `BayaanRootView.swift` internals.
public struct BayaanScreenSlots {
    public var homeView: (() -> AnyView)?
    public var mushafView: (() -> AnyView)?
    public var surahsView: (() -> AnyView)?
    public var searchView: (() -> AnyView)?
    public var hifzView: (() -> AnyView)?
    public var collectionView: (() -> AnyView)?
    public var adhkarView: ((_ categoryId: String?) -> AnyView)?
    public var settingsView: (() -> AnyView)?
    public var recitersBrowseView: ((_ initialRewayah: RewayahId?) -> AnyView)?
    public var reciterDetailView: ((_ reciterId: String) -> AnyView)?
    public var uploadsView: (() -> AnyView)?
    public var shareCardView: ((_ verseKey: VerseKey) -> AnyView)?

    public init(
        homeView: (() -> AnyView)? = nil,
        mushafView: (() -> AnyView)? = nil,
        surahsView: (() -> AnyView)? = nil,
        searchView: (() -> AnyView)? = nil,
        hifzView: (() -> AnyView)? = nil,
        collectionView: (() -> AnyView)? = nil,
        adhkarView: ((_ categoryId: String?) -> AnyView)? = nil,
        settingsView: (() -> AnyView)? = nil,
        recitersBrowseView: ((_ initialRewayah: RewayahId?) -> AnyView)? = nil,
        reciterDetailView: ((_ reciterId: String) -> AnyView)? = nil,
        uploadsView: (() -> AnyView)? = nil,
        shareCardView: ((_ verseKey: VerseKey) -> AnyView)? = nil
    ) {
        self.homeView = homeView
        self.mushafView = mushafView
        self.surahsView = surahsView
        self.searchView = searchView
        self.hifzView = hifzView
        self.collectionView = collectionView
        self.adhkarView = adhkarView
        self.settingsView = settingsView
        self.recitersBrowseView = recitersBrowseView
        self.reciterDetailView = reciterDetailView
        self.uploadsView = uploadsView
        self.shareCardView = shareCardView
    }
}
