import BayaanCoreModels
import Network
import Observation
import SwiftUI

// MARK: - NetworkStatusMonitor (`NWPathMonitor` + Transition-Only Transient Toasts)

public enum NetworkToastPreset: String, Hashable, Sendable {
    case error
    case done
    case none
}

public struct NetworkStatusToast: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let preset: NetworkToastPreset

    public init(id: UUID = UUID(), title: String, preset: NetworkToastPreset) {
        self.id = id
        self.title = title
        self.preset = preset
    }
}

/// Thread-safe holder cancelling `NWPathMonitor` cleanly in `deinit` under Swift 6 strict concurrency.
private final class NetworkPathMonitorBox: @unchecked Sendable {
    private let lock = NSLock()
    private var monitor: NWPathMonitor?

    var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return monitor != nil
    }

    func replace(with next: NWPathMonitor?) {
        lock.lock()
        let prev = monitor
        monitor = next
        lock.unlock()
        prev?.cancel()
    }

    func cancel() {
        replace(with: nil)
    }
}

/// Answers whether the internet can be reached over the current connection.
public typealias NetworkReachabilityProbe = @Sendable () async -> Bool

/// Exact 1:1 native Swift port of `origin/develop/components/NetworkStatusMonitor.tsx` +
/// `hooks/useNetworkMonitor.ts`:
/// - Driven by Apple's `Network.NWPathMonitor` on a background `.utility` queue
/// - `isOnline` also needs the internet check to get through, as on Wi-Fi without internet;
///   `isConnected` is the path alone
/// - Transition-only transient toast emitter (ZERO persistent always-on offline pill banner!):
///   * Cold start online -> silent
///   * Cold start offline -> error toast (`home:network.offline`)
///   * `online -> offline` -> error toast (`home:network.offline`)
///   * `offline -> online` -> done toast (`home:network.restored`) + invokes `onReconnectRetry?()`
///   * `isDisrupted: false -> true` -> error toast (`home:network.showingCached` or `home:network.backendUnreachable`)
///   * `isDisrupted: true -> false` -> silent (avoids double-firing alongside `Connection restored`).
@MainActor
@Observable
public final class NetworkStatusMonitor {
    public private(set) var isOnline: Bool = true
    public private(set) var isConnected: Bool = true
    public private(set) var isDisrupted: Bool = false
    public private(set) var usingStaleCache: Bool = false
    public private(set) var activeToast: NetworkStatusToast?

    #if DEBUG
    public var forceOfflineForTesting: Bool = false {
        didSet {
            evaluateConnectivityTransition()
        }
    }
    #endif

    public var onReconnectRetry: (@MainActor () -> Void)?

    private let engine: (any BayaanEngineProtocol)?
    private let monitorBox = NetworkPathMonitorBox()
    private let monitorQueue = DispatchQueue(label: "com.bayaan.network.monitor", qos: .utility)
    private var prevEffectiveOnline: Bool?
    private var prevDisrupted: Bool = false
    private var toastDismissTask: Task<Void, Never>?

    @ObservationIgnored private let reachabilityProbe: NetworkReachabilityProbe?
    @ObservationIgnored private var reachabilityTask: Task<Void, Never>?
    @ObservationIgnored private var isPathSatisfied = false
    /// Stays true until a check fails, so nothing is announced before the first answer.
    @ObservationIgnored private var isInternetReachable = true
    /// NetInfo's defaults (`reachabilityLongTimeout` and `reachabilityShortTimeout`).
    @ObservationIgnored var reachableCheckInterval: Duration = .seconds(60)
    @ObservationIgnored var unreachableCheckInterval: Duration = .seconds(5)

    /// NetInfo's default check, which React Native uses.
    private static let internetProbe: NetworkReachabilityProbe = {
        guard let url = URL(string: "https://clients3.google.com/generate_204") else { return true }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 204
    }

    /// Without an engine or a probe, the monitor follows the path alone, which is enough for an owner
    /// that shows no messages and only reads `isConnected`.
    public init(
        engine: (any BayaanEngineProtocol)? = nil,
        autoStart: Bool = true,
        reachabilityProbe: NetworkReachabilityProbe? = nil,
        onReconnectRetry: (@MainActor () -> Void)? = nil
    ) {
        self.engine = engine
        self.reachabilityProbe = reachabilityProbe ?? (engine == nil ? nil : Self.internetProbe)
        self.onReconnectRetry = onReconnectRetry
        if autoStart {
            start()
        }
    }

    deinit {
        monitorBox.cancel()
    }

    public func startIfNeeded() {
        guard !monitorBox.isActive else { return }
        start()
    }

    public func start() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = (path.status == .satisfied)
            let connected = (path.status != .unsatisfied)
            Task { @MainActor [weak self] in
                self?.pathDidChange(isSatisfied: satisfied, isConnected: connected)
            }
        }
        monitorBox.replace(with: monitor)
        monitor.start(queue: monitorQueue)
    }

    public func stop() {
        monitorBox.cancel()
        reachabilityTask?.cancel()
        reachabilityTask = nil
        dismissToast()
    }

    func pathDidChange(isSatisfied: Bool, isConnected nextConnected: Bool) {
        reachabilityTask?.cancel()
        reachabilityTask = nil
        // A path that only changed keeps the last answer until the new check ends, so Wi-Fi without
        // internet does not announce "Connection restored" at every update.
        if !isSatisfied || !isPathSatisfied {
            isInternetReachable = true
        }
        isPathSatisfied = isSatisfied
        applyPathStatus(isOnline: isSatisfied && isInternetReachable, isConnected: nextConnected)
        if isSatisfied {
            startReachabilityChecks()
        }
    }

    private func startReachabilityChecks() {
        guard let reachabilityProbe else { return }
        reachabilityTask = Task { [weak self] in
            while !Task.isCancelled {
                let isReachable = await reachabilityProbe()
                guard !Task.isCancelled, let delay = self?.applyReachability(isReachable) else { return }
                try? await Task.sleep(for: delay)
            }
        }
    }

    /// Returns the time until the next check.
    private func applyReachability(_ isReachable: Bool) -> Duration {
        isInternetReachable = isReachable
        if isOnline != isReachable {
            applyPathStatus(isOnline: isReachable, isConnected: isConnected)
        }
        return isReachable ? reachableCheckInterval : unreachableCheckInterval
    }

    public func applyPathStatus(isOnline nextOnline: Bool, isConnected nextConnected: Bool) {
        let wasOnline = isOnline
        isOnline = nextOnline
        isConnected = nextConnected
        evaluateConnectivityTransition()
        if !wasOnline && nextOnline {
            onReconnectRetry?()
        }
    }

    public func markApiDisrupted(usingStaleCache stale: Bool) {
        usingStaleCache = stale
        let wasDisrupted = prevDisrupted
        prevDisrupted = true
        isDisrupted = true
        guard !wasDisrupted else { return }
        let key = stale ? "home:network.showingCached" : "home:network.backendUnreachable"
        let enFallback = stale ? "Showing cached data" : "Backend unreachable"
        let arFallback = stale ? "يتم عرض البيانات المحفوظة مؤقتًا" : "تعذّر الوصول إلى الخادم"
        emitToast(title: localized(key, fallback: enFallback, arFallback: arFallback), preset: .error)
    }

    public func markApiHealthy() {
        prevDisrupted = false
        isDisrupted = false
        usingStaleCache = false
    }

    public func dismissToast() {
        toastDismissTask?.cancel()
        toastDismissTask = nil
        activeToast = nil
    }

    private func evaluateConnectivityTransition() {
        #if DEBUG
        let effectiveOnline = isOnline && !forceOfflineForTesting
        #else
        let effectiveOnline = isOnline
        #endif

        let prev = prevEffectiveOnline
        prevEffectiveOnline = effectiveOnline

        if prev == nil {
            if !effectiveOnline {
                emitToast(
                    title: localized(
                        "home:network.offline",
                        fallback: "No internet connection",
                        arFallback: "لا يوجد اتصال بالإنترنت"
                    ),
                    preset: .error
                )
            }
            return
        }

        guard prev != effectiveOnline else { return }
        if effectiveOnline {
            emitToast(
                title: localized(
                    "home:network.restored",
                    fallback: "Connection restored",
                    arFallback: "تمت استعادة الاتصال"
                ),
                preset: .done
            )
        } else {
            emitToast(
                title: localized(
                    "home:network.offline",
                    fallback: "No internet connection",
                    arFallback: "لا يوجد اتصال بالإنترنت"
                ),
                preset: .error
            )
        }
    }

    private func emitToast(title: String, preset: NetworkToastPreset) {
        let toast = NetworkStatusToast(title: title, preset: preset)
        activeToast = toast
        toastDismissTask?.cancel()
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, let self, self.activeToast?.id == toast.id else { return }
            self.activeToast = nil
        }
    }

    private func localized(_ key: String, fallback: String, arFallback: String? = nil) -> String {
        let isArabic: Bool = {
            if let engine { return engine.currentLanguage() == .ar }
            return Locale.preferredLanguages.first?.lowercased().hasPrefix("ar") == true
        }()
        let resolvedFallback = (isArabic ? arFallback : nil) ?? fallback
        guard let engine else { return resolvedFallback }
        let value = engine.translateLocalized(key, localizeDigits: true)
        return (value.isEmpty || value == key) ? resolvedFallback : value
    }
}

/// Non-persistent transient toast overlay matching `utils/toastUtils.ts` (`burnt` iOS SPIndicator style).
public struct NetworkStatusToastOverlayView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Bindable public var monitor: NetworkStatusMonitor
    public let language: LanguageCode

    public init(monitor: NetworkStatusMonitor, language: LanguageCode = .en) {
        self.monitor = monitor
        self.language = language
    }

    public var body: some View {
        Group {
            if let toast = monitor.activeToast {
                HStack(spacing: 10) {
                    Image(systemName: symbolName(for: toast.preset))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(symbolColor(for: toast.preset))

                    Text(toast.title)
                        .font(BayaanFont.ui(size: 13.5, weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(2)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    Capsule(style: .continuous)
                        .fill(theme.floatingPillColor)
                        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(theme.text.opacity(0.08), lineWidth: 1)
                )
                .onTapGesture {
                    monitor.dismissToast()
                }
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                .accessibilityAddTraits(.isStaticText)
                .accessibilityIdentifier("network_status_toast")
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.85), value: monitor.activeToast?.id)
    }

    private func symbolName(for preset: NetworkToastPreset) -> String {
        switch preset {
        case .error: return "wifi.slash"
        case .done: return "checkmark.circle.fill"
        case .none: return "info.circle"
        }
    }

    private func symbolColor(for preset: NetworkToastPreset) -> Color {
        switch preset {
        case .error: return theme.error
        case .done: return Color(bayaanHex: "#34C759")
        case .none: return theme.textSecondary
        }
    }
}

public extension View {
    /// Attaches the transition-only `NetworkStatusToastOverlayView` at the top safe edge.
    func networkStatusMonitorOverlay(
        _ monitor: NetworkStatusMonitor,
        language: LanguageCode = .en
    ) -> some View {
        overlay(alignment: .top) {
            NetworkStatusToastOverlayView(monitor: monitor, language: language)
                .padding(.top, 8)
                .padding(.horizontal, 16)
        }
    }
}
