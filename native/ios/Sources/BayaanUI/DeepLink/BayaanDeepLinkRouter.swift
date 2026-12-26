import BayaanCoreModels
import Foundation

/// A typed navigation destination decoded from a `bayaan://` custom-scheme URI,
/// `exp+bayaan://` dev URI, `https://[app.|www.]thebayaan.com/...` Universal Link,
/// ShareExtension handoff URL, or Widget action URI.
public enum BayaanDeepLinkDestination: Hashable, Sendable {
    /// App root (Home). Also the fallback for empty/root links.
    case home
    /// Surah directory.
    case surahs
    case search
    case collection
    /// `bayaan://collection/downloads` (LibraryShelfWidget downloads target).
    case collectionDownloads
    /// `bayaan://collection/playlists` (LibraryShelfWidget playlists target).
    case collectionPlaylists
    case settings
    case player
    /// `reciter/{slug}` or `reciter/{slug}/{surah}`, with optional `?rewayah=` and `?t=<seconds>`.
    case reciter(slug: String, surah: Int? = nil, rewayah: String? = nil, timestampSec: Int? = nil)
    /// `quran/{surah}` or `quran/{surah}/{ayah}` (also `quran/{surah}?ayah=` or `?v=`).
    case quran(surah: Int, ayah: Int? = nil)
    /// `mushaf/{page}` or `mushaf?page=N`. `nil` page resumes where the reader left off.
    case mushaf(page: Int? = nil, edition: String? = nil)
    /// `adhkar`, `adhkar/{superId}`, `adhkar/{superId}/{dhikrId}`, or `adhkar/{superId}?dhikr={dhikrId}`
    /// (`BayaanResolvedDeepLink.focusesDhikrInList` tells the last two apart).
    case adhkar(category: String? = nil, dhikrId: String? = nil)
    /// `bayaan://adhkar-playing` (Lock Screen / Live Activity tap opening the active Adhkar reader).
    case adhkarPlaying
    /// `bayaan://dataUrl=bayaanShareKey?nonce=<UUID>#<type>` (iOS ShareExtension handoff).
    case shareExtensionHandoff(rawUrl: String)
    /// `bayaan://widget/<action>?...` or `bayaan://widget-command?...` (Widget/Control/Shortcut IPC).
    case widgetAction(command: WidgetCommandModel)
    /// `bayaan://recitation-spike` (dev-only diagnostic route).
    case devRecitationSpike
    /// Any unrecognized or forbidden scheme/host/path.
    case unknown(raw: String)
}

/// Process-level cold-launch URL / Universal Link / Spotlight activity tracker (`[M9-M5]`).
///
/// Captures launch-time URL or userActivity presence in `BayaanAppDelegate` (before SwiftUI
/// mounts `BayaanRootView.onAppear`) so:
/// 1. Cold-launch Mushaf restore defers/cancels cleanly whenever the app was opened by a deep link.
/// 2. `.onOpenURL` / `.onContinueUserActivity` pass the exact `isInitial` flag (`true` on cold launch,
///    `false` on warm foreground links) to Rust `+native-intent` (`app/+native-intent.tsx`).
@MainActor
public enum BayaanLaunchLinkTracker {
    private static var pendingColdLaunchLink = false
    private static var hasConsumedInitialLink = false

    /// Whether UIKit launch/scene connection options carried an incoming URL, Universal Link,
    /// or Spotlight activity on cold launch.
    public static var hasColdLaunchLink: Bool {
        pendingColdLaunchLink
    }

    /// Marks that the current cold launch includes an incoming URL or user activity.
    public static func markColdLaunchLinkDetected() {
        guard !hasConsumedInitialLink else { return }
        pendingColdLaunchLink = true
    }

    /// Consumes the cold-launch link flag when the first incoming URL/activity arrives in SwiftUI.
    /// Returns `true` for the cold-launch link (`isInitial: true`) and `false` for all warm links.
    public static func consumeColdLaunchLink() -> Bool {
        if pendingColdLaunchLink && !hasConsumedInitialLink {
            pendingColdLaunchLink = false
            hasConsumedInitialLink = true
            return true
        }
        hasConsumedInitialLink = true
        return false
    }

    /// Resets tracker state (for deterministic unit tests).
    public static func resetForTesting() {
        pendingColdLaunchLink = false
        hasConsumedInitialLink = false
    }
}

/// Full Rust-parsed deep link envelope preserving canonical metadata alongside the
/// navigation `BayaanDeepLinkDestination` (theme hint, rewayah override, word focus,
/// anchor, single-instance Mushaf reuse, and cold-launch Mushaf restore cancellation).
public struct BayaanResolvedDeepLink: Hashable, Sendable {
    public let destination: BayaanDeepLinkDestination
    public let rustParsed: ParsedDeepLinkModel?
    public let rewayahHint: RewayahId?
    public let themeHint: DeepLinkThemeHintKind?
    public let focusWord: UInt16?
    public let anchor: String?
    public let reusesSingleMushafInstance: Bool
    public let cancelsColdMushafRestore: Bool
    public let isDevOnly: Bool

    /// `adhkar/{superId}?dhikr={dhikrId}` (the Adhkar widget) opens the list at that dhikr;
    /// `adhkar/{superId}/{dhikrId}` opens the dhikr itself.
    public var focusesDhikrInList: Bool {
        guard case let .adhkarCategory(_, focusDhikrId) = rustParsed?.route else { return false }
        return focusDhikrId != nil
    }

    public init(
        destination: BayaanDeepLinkDestination,
        rustParsed: ParsedDeepLinkModel? = nil,
        rewayahHint: RewayahId? = nil,
        themeHint: DeepLinkThemeHintKind? = nil,
        focusWord: UInt16? = nil,
        anchor: String? = nil,
        reusesSingleMushafInstance: Bool = false,
        cancelsColdMushafRestore: Bool = true,
        isDevOnly: Bool = false
    ) {
        self.destination = destination
        self.rustParsed = rustParsed
        self.rewayahHint = rewayahHint
        self.themeHint = themeHint
        self.focusWord = focusWord
        self.anchor = anchor
        self.reusesSingleMushafInstance = reusesSingleMushafInstance
        self.cancelsColdMushafRestore = cancelsColdMushafRestore
        self.isDevOnly = isDevOnly
    }
}

/// Thin Swift Deep-Link & Universal-Link Router delegating 100% of canonical URL parsing,
/// warm `+native-intent` rewriting, Universal Link host validation, forbidden-route rejection
/// (zero `hifz`/`khatmah`), ShareExtension handoff decoding, and Widget action URI parsing
/// strictly to Rust (`BayaanEngineProtocol`) (`M9-M4`, ADR-001).
public enum BayaanDeepLinkRouter {
    public static let scheme = "bayaan"
    public static let devScheme = "exp+bayaan"
    public static let webHost = "app.thebayaan.com"
    public static let trustedHosts: Set<String> = [
        "thebayaan.com",
        "www.thebayaan.com",
        "app.thebayaan.com",
    ]

    public static let minSurah = 1
    public static let maxSurah = 114
    public static let minPage = 1
    public static let maxPage = 604

    // MARK: - Rust Single-Source-of-Truth Router (Zero Duplicated Swift URL Parser)

    /// Parses a `URL` strictly via Rust `engine.parseDeepLinkWithContext(_:isInitial:)`.
    public static func parse(
        _ url: URL,
        engine: any BayaanEngineProtocol,
        isInitial: Bool = false
    ) -> BayaanDeepLinkDestination {
        parseDetailed(url.absoluteString, engine: engine, isInitial: isInitial).destination
    }

    /// Parses a raw URI string strictly via Rust `engine.parseDeepLinkWithContext(_:isInitial:)`.
    public static func parse(
        _ raw: String,
        engine: any BayaanEngineProtocol,
        isInitial: Bool = false
    ) -> BayaanDeepLinkDestination {
        parseDetailed(raw, engine: engine, isInitial: isInitial).destination
    }

    /// Full Rust-backed parse returning canonical `ParsedDeepLinkModel` metadata alongside
    /// the resolved `BayaanDeepLinkDestination`.
    ///
    /// Covers all 15 authoritative M9 patterns (`bayaan://`, `exp+bayaan://`,
    /// `https://[app.|www.]thebayaan.com/...`, `bayaanShareKey` ShareExtension handoff,
    /// `bayaan://collection/downloads`, `bayaan://collection/playlists`, `bayaan://widget/...`,
    /// warm `+native-intent` rewrites) and enforces `engine.shellIsForbiddenRoute(_:)`.
    public static func parseDetailed(
        _ raw: String,
        engine: any BayaanEngineProtocol,
        isInitial: Bool = false
    ) -> BayaanResolvedDeepLink {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return BayaanResolvedDeepLink(
                destination: .unknown(raw: trimmed),
                cancelsColdMushafRestore: false
            )
        }

        // Enforce Rust forbidden-route invariant (NO Hifz tab, NO Khatmah routes).
        if engine.shellIsForbiddenRoute(trimmed) {
            return BayaanResolvedDeepLink(
                destination: .unknown(raw: trimmed),
                cancelsColdMushafRestore: false
            )
        }

        // 1. Primary path: Rust canonical 15-pattern parser + warm `+native-intent` rewriter.
        if let parsed = try? engine.parseDeepLinkWithContext(trimmed, isInitial: isInitial) {
            return mapRustParsed(parsed, rawUrl: trimmed)
        }

        // 2. Direct 5-tab root shortcuts enumerated dynamically from Rust `engine.shellPrimaryTabs()`.
        if let tabRoot = parsePrimaryTabRootShortcut(trimmed, engine: engine) {
            return BayaanResolvedDeepLink(
                destination: tabRoot,
                rustParsed: nil,
                reusesSingleMushafInstance: false,
                cancelsColdMushafRestore: true,
                isDevOnly: false
            )
        }

        return BayaanResolvedDeepLink(
            destination: .unknown(raw: trimmed),
            cancelsColdMushafRestore: false
        )
    }

    /// Delegates warm native intent rewriting (`app/+native-intent.tsx`) directly to Rust.
    public static func rewriteWarmNativeIntent(
        path: String,
        isInitial: Bool,
        engine: any BayaanEngineProtocol
    ) -> String {
        engine.rewriteWarmNativeIntent(path: path, isInitial: isInitial)
    }

    /// Delegates canonical `bayaan://...` URL building directly to Rust.
    public static func toURLString(
        _ route: DeepLinkRouteModel,
        engine: any BayaanEngineProtocol
    ) -> String {
        engine.buildDeepLinkUrl(route)
    }

    /// Delegates canonical `bayaan://...` `URL` building directly to Rust.
    public static func toURL(
        _ route: DeepLinkRouteModel,
        engine: any BayaanEngineProtocol
    ) -> URL? {
        URL(string: engine.buildDeepLinkUrl(route))
    }

    /// Delegates public Universal Link (`https://app.thebayaan.com/...`) building directly to Rust.
    public static func toUniversalURL(
        _ route: DeepLinkRouteModel,
        engine: any BayaanEngineProtocol
    ) -> URL? {
        engine.buildUniversalLinkUrl(route).flatMap(URL.init(string:))
    }

    /// Maps a Rust `ParsedDeepLinkModel` to `BayaanResolvedDeepLink` with its metadata
    /// (`themeHint`, `rewayahHint`, `focusWord`, `anchor`, single-Mushaf reuse, cold-restore cancel).
    public static func mapRustParsed(
        _ parsed: ParsedDeepLinkModel,
        rawUrl: String
    ) -> BayaanResolvedDeepLink {
        switch parsed.route {
        case .player:
            return BayaanResolvedDeepLink(
                destination: .player,
                rustParsed: parsed,
                reusesSingleMushafInstance: parsed.reusesSingleMushafInstance,
                cancelsColdMushafRestore: parsed.cancelsColdMushafRestore,
                isDevOnly: parsed.isDevOnly
            )

        case .adhkarPlaying:
            return BayaanResolvedDeepLink(
                destination: .adhkarPlaying,
                rustParsed: parsed,
                reusesSingleMushafInstance: parsed.reusesSingleMushafInstance,
                cancelsColdMushafRestore: parsed.cancelsColdMushafRestore,
                isDevOnly: parsed.isDevOnly
            )

        case .adhkarRoot:
            return BayaanResolvedDeepLink(
                destination: .adhkar(category: nil, dhikrId: nil),
                rustParsed: parsed,
                reusesSingleMushafInstance: parsed.reusesSingleMushafInstance,
                cancelsColdMushafRestore: parsed.cancelsColdMushafRestore,
                isDevOnly: parsed.isDevOnly
            )

        case let .adhkarCategory(superId, focusDhikrId):
            return BayaanResolvedDeepLink(
                destination: .adhkar(category: superId, dhikrId: focusDhikrId),
                rustParsed: parsed,
                reusesSingleMushafInstance: parsed.reusesSingleMushafInstance,
                cancelsColdMushafRestore: parsed.cancelsColdMushafRestore,
                isDevOnly: parsed.isDevOnly
            )

        case let .adhkarReader(superId, dhikrId):
            return BayaanResolvedDeepLink(
                destination: .adhkar(category: superId, dhikrId: dhikrId),
                rustParsed: parsed,
                reusesSingleMushafInstance: parsed.reusesSingleMushafInstance,
                cancelsColdMushafRestore: parsed.cancelsColdMushafRestore,
                isDevOnly: parsed.isDevOnly
            )

        case let .mushafPage(page, theme):
            return BayaanResolvedDeepLink(
                destination: .mushaf(page: Int(page), edition: nil),
                rustParsed: parsed,
                themeHint: theme,
                reusesSingleMushafInstance: parsed.reusesSingleMushafInstance,
                cancelsColdMushafRestore: parsed.cancelsColdMushafRestore,
                isDevOnly: parsed.isDevOnly
            )

        case let .mushafQuery(page, surah, ayah, anchor, rewayah, theme):
            let dest: BayaanDeepLinkDestination
            if let page {
                dest = .mushaf(page: Int(page), edition: nil)
            } else if let surah {
                dest = .quran(surah: Int(surah), ayah: ayah.map(Int.init))
            } else {
                dest = .mushaf(page: nil, edition: nil)
            }
            return BayaanResolvedDeepLink(
                destination: dest,
                rustParsed: parsed,
                rewayahHint: rewayah,
                themeHint: theme,
                anchor: anchor,
                reusesSingleMushafInstance: parsed.reusesSingleMushafInstance,
                cancelsColdMushafRestore: parsed.cancelsColdMushafRestore,
                isDevOnly: parsed.isDevOnly
            )

        // A shared Quran link opens in the reader's own rewayah and names no word, as
        // `app/quran/[surah].tsx` passes only the surah and the ayah. The reader saves the rewayah it is
        // given, so somebody else's link would change it for good.
        case let .quranSurah(surah, ayah, _, theme):
            return BayaanResolvedDeepLink(
                destination: .quran(surah: Int(surah), ayah: ayah.map(Int.init)),
                rustParsed: parsed,
                themeHint: theme,
                reusesSingleMushafInstance: parsed.reusesSingleMushafInstance,
                cancelsColdMushafRestore: parsed.cancelsColdMushafRestore,
                isDevOnly: parsed.isDevOnly
            )

        case let .quranVerse(surah, ayah, _, _, theme):
            return BayaanResolvedDeepLink(
                destination: .quran(surah: Int(surah), ayah: Int(ayah)),
                rustParsed: parsed,
                themeHint: theme,
                reusesSingleMushafInstance: parsed.reusesSingleMushafInstance,
                cancelsColdMushafRestore: parsed.cancelsColdMushafRestore,
                isDevOnly: parsed.isDevOnly
            )

        case let .reciterRecitation(slug, surah, rewayahId, startSeconds):
            return BayaanResolvedDeepLink(
                destination: .reciter(
                    slug: slug,
                    surah: Int(surah),
                    rewayah: rewayahId,
                    timestampSec: startSeconds.map(Int.init)
                ),
                rustParsed: parsed,
                reusesSingleMushafInstance: parsed.reusesSingleMushafInstance,
                cancelsColdMushafRestore: parsed.cancelsColdMushafRestore,
                isDevOnly: parsed.isDevOnly
            )

        case let .reciterProfile(slug):
            return BayaanResolvedDeepLink(
                destination: .reciter(slug: slug, surah: nil, rewayah: nil, timestampSec: nil),
                rustParsed: parsed,
                reusesSingleMushafInstance: parsed.reusesSingleMushafInstance,
                cancelsColdMushafRestore: parsed.cancelsColdMushafRestore,
                isDevOnly: parsed.isDevOnly
            )

        case .collectionDownloads:
            return BayaanResolvedDeepLink(
                destination: .collectionDownloads,
                rustParsed: parsed,
                reusesSingleMushafInstance: parsed.reusesSingleMushafInstance,
                cancelsColdMushafRestore: parsed.cancelsColdMushafRestore,
                isDevOnly: parsed.isDevOnly
            )

        case .collectionPlaylists:
            return BayaanResolvedDeepLink(
                destination: .collectionPlaylists,
                rustParsed: parsed,
                reusesSingleMushafInstance: parsed.reusesSingleMushafInstance,
                cancelsColdMushafRestore: parsed.cancelsColdMushafRestore,
                isDevOnly: parsed.isDevOnly
            )

        case .shareExtensionHandoff:
            return BayaanResolvedDeepLink(
                destination: .shareExtensionHandoff(rawUrl: rawUrl),
                rustParsed: parsed,
                reusesSingleMushafInstance: false,
                cancelsColdMushafRestore: true,
                isDevOnly: false
            )

        case .devRecitationSpike:
            return BayaanResolvedDeepLink(
                destination: .devRecitationSpike,
                rustParsed: parsed,
                reusesSingleMushafInstance: false,
                cancelsColdMushafRestore: true,
                isDevOnly: true
            )

        case let .widgetAction(command):
            return BayaanResolvedDeepLink(
                destination: .widgetAction(command: command),
                rustParsed: parsed,
                reusesSingleMushafInstance: false,
                cancelsColdMushafRestore: true,
                isDevOnly: false
            )
        }
    }

    private static func parsePrimaryTabRootShortcut(
        _ raw: String,
        engine: any BayaanEngineProtocol
    ) -> BayaanDeepLinkDestination? {
        guard let url = URL(string: raw), let schemeName = url.scheme?.lowercased() else {
            return nil
        }

        let targetName: String
        if schemeName == scheme || schemeName == devScheme {
            let host = url.host?.lowercased() ?? ""
            let pathSegs = url.pathComponents.filter { $0 != "/" }
            if !host.isEmpty && pathSegs.isEmpty {
                targetName = host
            } else if host.isEmpty && pathSegs.count == 1 {
                targetName = pathSegs[0].lowercased()
            } else if host.isEmpty && pathSegs.isEmpty {
                return .home
            } else {
                return nil
            }
        } else if schemeName == "https",
                  let host = url.host?.lowercased(),
                  trustedHosts.contains(host),
                  url.pathComponents.filter({ $0 != "/" }).isEmpty
        {
            return .home
        } else {
            return nil
        }

        // Only allow the 5 primary shell tabs returned by Rust.
        let allowedTabs = Set(engine.shellPrimaryTabs().map(\.id))
        switch targetName {
        case "home" where allowedTabs.contains(.home): return .home
        case "surahs" where allowedTabs.contains(.surahs): return .surahs
        case "search" where allowedTabs.contains(.search): return .search
        case "collection" where allowedTabs.contains(.collection): return .collection
        case "settings" where allowedTabs.contains(.settings): return .settings
        default: return nil
        }
    }
}
