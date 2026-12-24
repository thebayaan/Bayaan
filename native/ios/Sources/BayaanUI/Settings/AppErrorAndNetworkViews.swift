import BayaanCoreModels
import Network
import Observation
import SwiftUI

// MARK: - Provider-Free AppErrorScreen (`components/AppErrorScreen.tsx` + `constants/rootColors.ts`)

/// Provider-free full-screen error surface matching `origin/develop/components/AppErrorScreen.tsx`:
/// - Depends on ZERO theme, font, or icon providers (reads `@Environment(\.colorScheme)` directly)
/// - Uses exact `ROOT_COLORS` tokens (`#f4f3ec`/`#1c1c1e`/`#5a5a5f` light; `#07121a`/`#f2f2f7`/`#a1a1a6` dark)
/// - `safeText` helper guarantees readable English fallbacks even if i18n or branding fails
/// - Omits retry button cleanly when `onRetry == nil` (e.g. font error or exhausted retry budget).
public struct AppErrorScreen: View {
    @Environment(\.colorScheme) private var colorScheme

    public let title: String
    public let message: String
    public let retryLabel: String
    public let onRetry: (() -> Void)?
    public let continueLabel: String
    /// Opens the app anyway, for a failed React Native import that keeps failing.
    public let onContinue: (() -> Void)?

    public init(
        message: String,
        title: String? = nil,
        retryLabel: String? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        onRetry: (() -> Void)? = nil,
        onContinue: (() -> Void)? = nil
    ) {
        let isArabic = Self.detectArabic(engine: engine)
        self.message = message
        self.title = title ?? Self.safeText({
            engine?.translateLocalized("common:status.error", localizeDigits: true) ?? ""
        }, key: "common:status.error", fallback: isArabic ? "حدث خطأ ما" : "Something went wrong")
        self.retryLabel = retryLabel ?? Self.safeText({
            engine?.translateLocalized("common:actions.tryAgain", localizeDigits: true) ?? ""
        }, key: "common:actions.tryAgain", fallback: isArabic ? "حاول مجددًا" : "Try again")
        self.onRetry = onRetry
        self.continueLabel = Self.safeText({
            engine?.translateLocalized("common:app.continueWithoutOldData", localizeDigits: true) ?? ""
        }, key: "common:app.continueWithoutOldData", fallback: isArabic
            ? "المتابعة دون البيانات السابقة"
            : "Continue without your previous data")
        self.onContinue = onContinue
    }

    private static func detectArabic(engine: (any BayaanEngineProtocol)?) -> Bool {
        if let engine {
            return engine.currentLanguage() == .ar
        }
        return Locale.preferredLanguages.first?.lowercased().hasPrefix("ar") == true
    }

    /// Safely resolves localized text without rejecting valid localized strings containing `:`
    /// (e.g. `"Setup failed: ..."` or `"فشل الإعداد: ..."` — `M8-M6`).
    public static func safeText(
        _ read: () -> String,
        key: String? = nil,
        fallback: String
    ) -> String {
        let value = read().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return fallback }
        if let key, value == key {
            return fallback
        }
        if key == nil, Self.looksLikeUntranslatedI18nKey(value) {
            return fallback
        }
        return value
    }

    private static func looksLikeUntranslatedI18nKey(_ value: String) -> Bool {
        guard !value.contains(where: \.isWhitespace) else { return false }
        let parts = value.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        let ns = parts[0]
        let path = parts[1]
        guard !ns.isEmpty, !path.isEmpty, path.contains(".") else { return false }
        return ns.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
            && path.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "_" || $0 == "-") }
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let bgColor = Color(bayaanHex: isDark ? "#07121a" : "#f4f3ec")
        let textColor = Color(bayaanHex: isDark ? "#f2f2f7" : "#1c1c1e")
        let secondaryColor = Color(bayaanHex: isDark ? "#a1a1a6" : "#5a5a5f")

        VStack(spacing: 0) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(textColor)
                .multilineTextAlignment(.center)
                .padding(.bottom, 12)

            Text(message)
                .font(.subheadline)
                .lineSpacing(4)
                .foregroundStyle(secondaryColor)
                .multilineTextAlignment(.center)
                .padding(.bottom, 24)

            if let onRetry {
                Button(action: onRetry) {
                    Text(retryLabel)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(bgColor)
                        .padding(.vertical, 12)
                        .padding(.horizontal, 28)
                        .background(textColor, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(retryLabel)
                .accessibilityIdentifier("app-error-screen-retry")
            }

            if let onContinue {
                Button(action: onContinue) {
                    Text(continueLabel)
                        .font(.subheadline)
                        .foregroundStyle(secondaryColor)
                        .padding(.vertical, 12)
                        .padding(.horizontal, 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
                .accessibilityIdentifier("app-error-screen-continue")
            }
        }
        .padding(.horizontal, 32)
        .padding(.top, 64)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(bgColor.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("app-error-screen")
    }
}

/// Session-wide retry budget matching `components/ErrorBoundary.tsx` (`MAX_RETRIES = 2`),
/// sourced from Rust `engine.settingsTelemetryConfig().errorBoundaryMaxSessionRetries`.
@MainActor
@Observable
public final class AppErrorBoundaryState {
    public static let maxRetries: Int = 2

    public private(set) var maxSessionRetries: Int
    public private(set) var retryCount: Int = 0
    public private(set) var activeErrorMessage: String?
    /// Only screen crashes use up the budget; a failed startup can always be tried again (`app/_layout.tsx:530-541`).
    private var isBootstrapFailure = false

    public init(engine: (any BayaanEngineProtocol)? = nil) {
        if let engine {
            self.maxSessionRetries = max(1, Int(engine.settingsTelemetryConfig().errorBoundaryMaxSessionRetries))
        } else {
            self.maxSessionRetries = Self.maxRetries
        }
    }

    public var canRetry: Bool {
        isBootstrapFailure || retryCount < maxSessionRetries
    }

    public func captureFailure(
        error: Error? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        appName: String = "Bayaan",
        telemetry: BayaanAnalyticsPolicyCoordinator? = nil
    ) {
        isBootstrapFailure = false
        if let engine {
            maxSessionRetries = max(1, Int(engine.settingsTelemetryConfig().errorBoundaryMaxSessionRetries))
        }
        let isArabic: Bool = {
            if let engine { return engine.currentLanguage() == .ar }
            return Locale.preferredLanguages.first?.lowercased().hasPrefix("ar") == true
        }()
        let resolvedAppName: String = {
            if isArabic && appName == "Bayaan" {
                return AppErrorScreen.safeText({
                    engine?.translateLocalized("common:app.name", localizeDigits: true) ?? ""
                }, key: "common:app.name", fallback: "بيان")
            }
            return appName
        }()
        if canRetry {
            activeErrorMessage = AppErrorScreen.safeText({
                engine?.translateWithLocalized(
                    key: "home:errorBoundary.message",
                    params: [TranslationParam(key: "appName", value: resolvedAppName)],
                    localizeDigits: true
                ) ?? ""
            }, key: "home:errorBoundary.message", fallback: isArabic
                ? "واجه تطبيق \(resolvedAppName) خطأً غير متوقع في هذه الشاشة. تنزيلاتك والعناصر المحفوظة في أمان."
                : "The app hit an unexpected error on this screen.")
        } else {
            activeErrorMessage = AppErrorScreen.safeText({
                engine?.translateWithLocalized(
                    key: "home:errorBoundary.repeat",
                    params: [TranslationParam(key: "appName", value: resolvedAppName)],
                    localizeDigits: true
                ) ?? ""
            }, key: "home:errorBoundary.repeat", fallback: isArabic
                ? "يواجه تطبيق \(resolvedAppName) أخطاءً متكررة. يُرجى إغلاق التطبيق تمامًا ثم فتحه من جديد."
                : "The app keeps hitting errors. Close it fully and open it again.")
        }

        if let telemetry {
            let desc = error?.localizedDescription ?? activeErrorMessage ?? "Unhandled screen failure"
            Task { @MainActor in
                await telemetry.captureErrorBoundaryFailure(
                    desc,
                    context: [
                        "source": "error_boundary",
                        "retry_count": String(self.retryCount),
                        "can_retry": self.canRetry ? "true" : "false",
                    ]
                )
            }
        }
    }

    /// Surfaces a startup / bootstrap initialization failure (`common:app.initError`) instead of calling `fatalError` (`M8-B2`).
    public func captureBootstrapFailure(
        message rawErrorMessage: String,
        engine: (any BayaanEngineProtocol)? = nil,
        telemetry: BayaanAnalyticsPolicyCoordinator? = nil
    ) {
        isBootstrapFailure = true
        let isArabic: Bool = {
            if let engine { return engine.currentLanguage() == .ar }
            return Locale.preferredLanguages.first?.lowercased().hasPrefix("ar") == true
        }()
        let initFallback = isArabic
            ? "تعذّرت تهيئة المشغّل: \(rawErrorMessage)"
            : "Setup failed: \(rawErrorMessage)"
        activeErrorMessage = AppErrorScreen.safeText({
            engine?.translateWithLocalized(
                key: "common:app.initError",
                params: [TranslationParam(key: "message", value: rawErrorMessage)],
                localizeDigits: true
            ) ?? initFallback
        }, key: "common:app.initError", fallback: initFallback)

        if let telemetry {
            Task { @MainActor in
                await telemetry.captureErrorBoundaryFailure(
                    rawErrorMessage,
                    context: ["source": "bootstrap"]
                )
            }
        }
    }

    public func consumeRetry(resetAction: () -> Void) {
        guard canRetry else { return }
        if isBootstrapFailure {
            isBootstrapFailure = false
        } else {
            retryCount += 1
        }
        activeErrorMessage = nil
        resetAction()
    }
}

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

// MARK: - Native PostHog HTTP Batch Client & Fail-Closed Sentry Client (`M8-B2`)

public typealias TelemetryHTTPTransport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

/// One value of an event's properties (`Record<string, string | number | boolean | null>`).
public enum AnalyticsPropertyValue: Equatable, Sendable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case null

    fileprivate var jsonObject: Any {
        switch self {
        case let .string(value): return value
        case let .int(value): return value
        // JSONSerialization raises an exception for NaN and infinity.
        case let .double(value): return value.isFinite ? value as Any : NSNull()
        case let .bool(value): return value
        case .null: return NSNull()
        }
    }
}

extension AnalyticsPropertyValue: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) {
        self = .string(value)
    }
}

extension AnalyticsPropertyValue: Decodable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else {
            self = .string(try container.decode(String.self))
        }
    }
}

/// Whether a failed request can succeed later. Other statuses, such as a wrong key, never will.
private func isRetryableTelemetryStatus(_ statusCode: Int) -> Bool {
    statusCode == 408 || statusCode == 429 || statusCode >= 500
}

/// Native Swift PostHog HTTP `/batch/` client obeying Rust `TelemetryConfigModel`
/// (`host: https://us.i.posthog.com`, `flushAt: 20`, `flushIntervalMs: 30_000`, `platform: "mobile"`,
/// fail-closed `optOut` default, anonymous device ID persisted in Rust `UserDb` — zero `UserDefaults`).
@MainActor
public final class BayaanPostHogClient {
    public struct QueuedEvent: Equatable, Sendable {
        /// Lets PostHog drop an event that is sent again after an answer got lost.
        public let uuid: String
        public let event: String
        public let distinctId: String
        public let properties: [String: AnalyticsPropertyValue]
        public let timestampISO8601: String
    }

    public let host: String
    public let apiKey: String
    public let flushAt: Int
    public let flushIntervalMs: UInt64
    public let platform: String
    public let distinctId: String

    public private(set) var isOptedIn: Bool
    public private(set) var queuedEvents: [QueuedEvent] = []
    public private(set) var sentBatchCount: Int = 0

    private let transport: TelemetryHTTPTransport
    private var flushTimerTask: Task<Void, Never>?
    /// After a failed flush only the timer sends again, not every new event.
    private var isWaitingToRetry = false
    /// Goes up at each opt-out, so a request that fails afterwards does not bring its events back.
    private var optOutCount = 0

    /// Limit of the React Native SDK (`maxQueueSize`). The oldest events go first.
    static let maxQueueSize = 1_000

    private static let deviceIdPrefKey = "analytics.device_id"

    public init(
        config: TelemetryConfigModel,
        engine: any BayaanEngineProtocol,
        apiKey: String? = nil,
        transport: TelemetryHTTPTransport? = nil
    ) {
        self.host = config.posthogHost.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.apiKey = apiKey
            ?? (Bundle.main.object(forInfoDictionaryKey: "BAYAAN_POSTHOG_API_KEY") as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ProcessInfo.processInfo.environment["BAYAAN_POSTHOG_API_KEY"]?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ""
        self.flushAt = max(1, Int(config.posthogFlushAt))
        self.flushIntervalMs = max(1_000, config.posthogFlushIntervalMs)
        self.platform = config.posthogPlatform
        self.isOptedIn = !config.analyticsOptOutDefault
        self.distinctId = Self.loadOrCreateDeviceId(engine: engine)
        self.transport = transport ?? { request in
            try await URLSession.shared.data(for: request)
        }
    }

    deinit {
        flushTimerTask?.cancel()
    }

    public func optIn() {
        isOptedIn = true
    }

    public func optOut() {
        isOptedIn = false
        optOutCount += 1
        isWaitingToRetry = false
        queuedEvents.removeAll()
        flushTimerTask?.cancel()
        flushTimerTask = nil
    }

    public func applyOptIn(_ enabled: Bool) {
        if enabled {
            optIn()
        } else {
            optOut()
        }
    }

    @discardableResult
    public func capture(event: String, properties: [String: String] = [:]) -> Bool {
        capture(event: event, properties: properties.mapValues { AnalyticsPropertyValue.string($0) }, timestamp: nil)
    }

    /// `timestamp` dates an event that happened earlier, such as one queued by a widget.
    @discardableResult
    public func capture(
        event: String,
        properties: [String: AnalyticsPropertyValue],
        timestamp: Date? = nil
    ) -> Bool {
        guard isOptedIn else { return false }
        var merged = properties
        merged["platform"] = .string(platform)
        merged["$lib"] = .string("bayaan-ios-native")
        merged["app_version"] = .string(SettingsAppVersion.semanticVersion)
        let item = QueuedEvent(
            uuid: UUID().uuidString.lowercased(),
            event: event,
            distinctId: distinctId,
            properties: merged,
            timestampISO8601: Self.iso8601String(timestamp ?? Date())
        )
        queuedEvents.append(item)
        trimQueue()
        // A build without a key can never send.
        guard !apiKey.isEmpty else { return true }
        if queuedEvents.count >= flushAt, !isWaitingToRetry {
            Task { @MainActor [weak self] in
                await self?.flush()
            }
        } else {
            scheduleIntervalFlushIfNeeded()
        }
        return true
    }

    public func captureLifecycleEvent(
        _ event: AnalyticsLifecycleEventKind,
        properties: [String: AnalyticsPropertyValue] = [:]
    ) {
        let name: String
        switch event {
        case .appOpened: name = "app_opened"
        case .appBackgrounded: name = "app_backgrounded"
        }
        let enqueued = capture(event: name, properties: properties, timestamp: nil)
        if enqueued && event == .appBackgrounded {
            Task { @MainActor [weak self] in
                await self?.flush()
            }
        }
    }

    @discardableResult
    public func flush() async -> Bool {
        flushTimerTask?.cancel()
        flushTimerTask = nil
        guard isOptedIn, !queuedEvents.isEmpty else {
            if !isOptedIn { queuedEvents.removeAll() }
            return false
        }
        guard !apiKey.isEmpty, let url = URL(string: "\(host)/batch/") else {
            return false
        }
        let batch = queuedEvents
        let optOutCountAtStart = optOutCount
        queuedEvents.removeAll()

        let serializedBatch: [[String: Any]] = batch.map { item in
            [
                "uuid": item.uuid,
                "event": item.event,
                "distinct_id": item.distinctId,
                "properties": item.properties.mapValues { $0.jsonObject },
                "timestamp": item.timestampISO8601,
            ]
        }
        let payload: [String: Any] = [
            "api_key": apiKey,
            "batch": serializedBatch,
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return false
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15
        request.httpBody = body

        do {
            let (_, response) = try await transport(request)
            if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
                if isRetryableTelemetryStatus(http.statusCode), optOutCount == optOutCountAtStart {
                    requeue(batch)
                }
                return false
            }
            isWaitingToRetry = false
            sentBatchCount += 1
            return true
        } catch {
            if optOutCount == optOutCountAtStart {
                requeue(batch)
            }
            return false
        }
    }

    private func requeue(_ batch: [QueuedEvent]) {
        queuedEvents.insert(contentsOf: batch, at: 0)
        trimQueue()
        isWaitingToRetry = true
        scheduleIntervalFlushIfNeeded()
    }

    private func trimQueue() {
        if queuedEvents.count > Self.maxQueueSize {
            queuedEvents.removeFirst(queuedEvents.count - Self.maxQueueSize)
        }
    }

    private func scheduleIntervalFlushIfNeeded() {
        guard flushTimerTask == nil else { return }
        let delayNs = flushIntervalMs * 1_000_000
        flushTimerTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled, let self else { return }
            self.flushTimerTask = nil
            await self.flush()
        }
    }

    private static func loadOrCreateDeviceId(engine: any BayaanEngineProtocol) -> String {
        if let raw = try? engine.getPreference(key: deviceIdPrefKey) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let unwrapped: String
            if trimmed.hasPrefix("\""), trimmed.hasSuffix("\""),
               let data = trimmed.data(using: .utf8),
               let decoded = try? JSONDecoder().decode(String.self, from: data)
            {
                unwrapped = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                unwrapped = trimmed
            }
            if !unwrapped.isEmpty {
                return unwrapped
            }
        }
        let generated = UUID().uuidString.lowercased()
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: deviceIdPrefKey, value: generated, updatedAtMs: nowMs)
        return generated
    }

    private static func iso8601String(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

/// Fail-closed post-hydration Sentry envelope transport (`_layout.tsx:121-154` + `ErrorBoundary.tsx`):
/// - Configures `release` via Rust `settingsSentryReleaseTag`, `dist`, `tracesSampleRate: 0.2`,
///   and `enableAutoSessionTracking: true`
/// - Enforces fail-closed `beforeSend` check (`isEnabledProvider()`) BEFORE enqueueing or sending
///   any crash/error event (drops 100% of events before hydration or when user opts out)
/// - Supports explicit `flush()` for `ErrorBoundary` capture parity.
@MainActor
public final class BayaanSentryClient {
    public struct CapturedEnvelope: Equatable, Sendable {
        public let eventId: String
        public let message: String
        public let releaseTag: String
        public let dist: String
        public let context: [String: String]
    }

    public let dsn: String
    public let releaseTag: String
    public let dist: String
    public let tracesSampleRate: Double
    public let enableAutoSessionTracking: Bool

    public var isEnabledProvider: () -> Bool

    public private(set) var pendingEnvelopes: [CapturedEnvelope] = []
    public private(set) var sentEnvelopeCount: Int = 0
    public private(set) var droppedBeforeSendCount: Int = 0

    private let transport: TelemetryHTTPTransport
    private var retryTask: Task<Void, Never>?
    /// Goes up at each opt-out, so a request that fails afterwards does not bring its errors back.
    private var discardCount = 0

    /// Default of the Sentry SDK (`maxCacheItems`). The oldest errors go first.
    static let maxPendingEnvelopes = 30
    private static let retryDelay: Duration = .seconds(30)

    public init(
        config: TelemetryConfigModel,
        releaseTag: String,
        dist: String = SettingsAppVersion.buildNumber,
        dsn: String? = nil,
        isEnabledProvider: @escaping () -> Bool = { false },
        transport: TelemetryHTTPTransport? = nil
    ) {
        self.dsn = dsn
            ?? (Bundle.main.object(forInfoDictionaryKey: "BAYAAN_SENTRY_DSN") as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ProcessInfo.processInfo.environment["BAYAAN_SENTRY_DSN"]?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ""
        self.releaseTag = releaseTag
        self.dist = dist
        self.tracesSampleRate = config.sentryTracesSampleRate
        self.enableAutoSessionTracking = config.sentryAutoSessionTracking
        self.isEnabledProvider = isEnabledProvider
        self.transport = transport ?? { request in
            try await URLSession.shared.data(for: request)
        }
    }

    @discardableResult
    public func captureError(_ message: String, context: [String: String] = [:]) -> Bool {
        // Fail-closed post-hydration beforeSend gate (`AnalyticsService.ts:58-61`).
        guard isEnabledProvider() else {
            droppedBeforeSendCount += 1
            return false
        }
        let envelope = CapturedEnvelope(
            eventId: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
            message: message,
            releaseTag: releaseTag,
            dist: dist,
            context: context
        )
        pendingEnvelopes.append(envelope)
        trimPending()
        return true
    }

    /// Drops the errors that wait to be sent, when the user opts out.
    public func discardPending() {
        discardCount += 1
        droppedBeforeSendCount += pendingEnvelopes.count
        pendingEnvelopes.removeAll()
        retryTask?.cancel()
        retryTask = nil
    }

    @discardableResult
    public func flush() async -> Bool {
        retryTask?.cancel()
        retryTask = nil
        guard isEnabledProvider() else {
            discardPending()
            return false
        }
        guard !pendingEnvelopes.isEmpty,
              let parsed = Self.parseDSN(dsn)
        else {
            return false
        }
        let toSend = pendingEnvelopes
        let discardCountAtStart = discardCount
        pendingEnvelopes.removeAll()

        var allSucceeded = true
        for (index, item) in toSend.enumerated() {
            guard let body = Self.encodeEnvelopeBody(item, dsn: dsn) else {
                allSucceeded = false
                continue
            }
            var request = URLRequest(url: parsed.envelopeURL)
            request.httpMethod = "POST"
            request.setValue("application/x-sentry-envelope", forHTTPHeaderField: "Content-Type")
            request.setValue(
                "Sentry sentry_version=7, sentry_client=bayaan-ios-native/1.0, sentry_key=\(parsed.publicKey)",
                forHTTPHeaderField: "X-Sentry-Auth"
            )
            request.timeoutInterval = 10
            request.httpBody = body
            do {
                let (_, response) = try await transport(request)
                if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
                    if isRetryableTelemetryStatus(http.statusCode) {
                        requeue(toSend[index...], unlessDiscardedSince: discardCountAtStart)
                        return false
                    }
                    allSucceeded = false
                } else {
                    sentEnvelopeCount += 1
                }
            } catch {
                requeue(toSend[index...], unlessDiscardedSince: discardCountAtStart)
                return false
            }
            guard discardCount == discardCountAtStart else { return false }
        }
        return allSucceeded
    }

    private func requeue(_ envelopes: ArraySlice<CapturedEnvelope>, unlessDiscardedSince start: Int) {
        guard discardCount == start, isEnabledProvider() else { return }
        pendingEnvelopes.insert(contentsOf: envelopes, at: 0)
        trimPending()
        guard retryTask == nil else { return }
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: Self.retryDelay)
            guard !Task.isCancelled, let self else { return }
            self.retryTask = nil
            await self.flush()
        }
    }

    private func trimPending() {
        if pendingEnvelopes.count > Self.maxPendingEnvelopes {
            pendingEnvelopes.removeFirst(pendingEnvelopes.count - Self.maxPendingEnvelopes)
        }
    }

    private struct ParsedDSN {
        let envelopeURL: URL
        let publicKey: String
    }

    private static func parseDSN(_ raw: String) -> ParsedDSN? {
        guard !raw.isEmpty,
              let url = URL(string: raw),
              let scheme = url.scheme,
              let host = url.host,
              let publicKey = url.user, !publicKey.isEmpty
        else {
            return nil
        }
        let projectId = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !projectId.isEmpty else { return nil }
        let portSegment = url.port.map { ":\($0)" } ?? ""
        guard let envelopeURL = URL(string: "\(scheme)://\(host)\(portSegment)/api/\(projectId)/envelope/") else {
            return nil
        }
        return ParsedDSN(envelopeURL: envelopeURL, publicKey: publicKey)
    }

    private static func encodeEnvelopeBody(_ item: CapturedEnvelope, dsn: String) -> Data? {
        let headerObj: [String: Any] = [
            "event_id": item.eventId,
            "dsn": dsn,
        ]
        let itemHeaderObj: [String: Any] = ["type": "event"]
        let eventPayloadObj: [String: Any] = [
            "event_id": item.eventId,
            "level": "error",
            "platform": "cocoa",
            "release": item.releaseTag,
            "dist": item.dist,
            "message": item.message,
            "extra": item.context,
        ]
        guard let h1 = try? JSONSerialization.data(withJSONObject: headerObj),
              let h2 = try? JSONSerialization.data(withJSONObject: itemHeaderObj),
              let p = try? JSONSerialization.data(withJSONObject: eventPayloadObj)
        else {
            return nil
        }
        var out = Data()
        out.append(h1)
        out.append(0x0A)
        out.append(h2)
        out.append(0x0A)
        out.append(p)
        out.append(0x0A)
        return out
    }
}

// MARK: - Fail-Closed Analytics & Telemetry Coordinator (PostHog + Sentry via Rust)

/// Production Swift telemetry coordinator over Rust's `settingsTelemetryConfig`,
/// `settingsEvaluateAnalyticsPolicy`, `settingsAnalyticsLifecycleOnMount`,
/// `settingsAnalyticsLifecycleTransition`, and `settingsSentryReleaseTag` (`M8-B2`).
///
/// Guarantees fail-closed behavior before `AppSettingsStore.hasHydratedAnalyticsConsent` flips `true`,
/// automatically wires native `BayaanPostHogClient` + fail-closed `BayaanSentryClient`, and sends
/// `app_opened` only once a window is active, not at a CarPlay or other background launch.
@MainActor
@Observable
public final class BayaanAnalyticsPolicyCoordinator {
    public let settingsStore: AppSettingsStore
    public let buildAnalyticsEnabled: Bool
    public let telemetryConfig: TelemetryConfigModel
    public let postHogClient: BayaanPostHogClient
    public let sentryClient: BayaanSentryClient

    public private(set) var posthogAttached: Bool = false
    public private(set) var wasBackgrounded: Bool = false

    public var onApplyPostHogOptIn: ((Bool) -> Void)?
    public var onCaptureLifecycleEvent: ((AnalyticsLifecycleEventKind) -> Void)?

    /// Milliseconds listened since the process started. `total_listen_ms` is left out until the
    /// player supplies it.
    public var listenedMsSinceLaunch: (() -> Int)?

    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var sessionStartedAt: Date
    @ObservationIgnored private var listenedMsAtSessionStart = 0

    /// The app creates this in `App.init`, before UIKit knows the application state, so a launch
    /// counts as a background one until `handleLifecycleState(.active)`.
    public init(
        settingsStore: AppSettingsStore,
        buildAnalyticsEnabled: Bool? = nil,
        initialLifecycleState: AppLifecycleStateKind = .background,
        postHogApiKey: String? = nil,
        sentryDsn: String? = nil,
        postHogTransport: TelemetryHTTPTransport? = nil,
        sentryTransport: TelemetryHTTPTransport? = nil,
        autoAttachDefaultClients: Bool = true,
        now: @escaping () -> Date = { Date() }
    ) {
        let infoEnabled = (Bundle.main.object(forInfoDictionaryKey: "BAYAAN_ANALYTICS_ENABLED") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let envEnabled = (ProcessInfo.processInfo.environment["BAYAAN_ANALYTICS_ENABLED"] ?? infoEnabled) != "false"
        let resolvedBuildEnabled = buildAnalyticsEnabled ?? envEnabled
        let config = settingsStore.engine.settingsTelemetryConfig()
        let meta = settingsStore.engine.settingsAboutMetadata()
        let releaseTag = settingsStore.engine.settingsSentryReleaseTag(
            appId: meta.iosBundleId,
            semanticVersion: SettingsAppVersion.semanticVersion,
            buildNumber: SettingsAppVersion.buildNumber
        )

        self.now = now
        self.sessionStartedAt = now()
        self.settingsStore = settingsStore
        self.buildAnalyticsEnabled = resolvedBuildEnabled
        self.telemetryConfig = config
        self.postHogClient = BayaanPostHogClient(
            config: config,
            engine: settingsStore.engine,
            apiKey: postHogApiKey,
            transport: postHogTransport
        )
        self.sentryClient = BayaanSentryClient(
            config: config,
            releaseTag: releaseTag,
            dist: SettingsAppVersion.buildNumber,
            dsn: sentryDsn,
            transport: sentryTransport
        )

        let mountStep = settingsStore.engine.settingsAnalyticsLifecycleOnMount(initialState: initialLifecycleState)
        self.wasBackgrounded = mountStep.nowBackgrounded

        self.sentryClient.isEnabledProvider = { [weak self] in
            self?.policyStatus.isSentryEnabled ?? false
        }

        if autoAttachDefaultClients {
            self.onApplyPostHogOptIn = { [weak postHogClient] granted in
                postHogClient?.applyOptIn(granted)
            }
            self.onCaptureLifecycleEvent = { [weak self] event in
                guard let self else { return }
                self.postHogClient.captureLifecycleEvent(event, properties: self.sessionProperties(for: event))
            }
            attachPostHog()
            if let mountEvent = mountStep.emittedEvent, policyStatus.canCapturePosthog {
                onCaptureLifecycleEvent?(mountEvent)
            }
        }
    }

    public var policyStatus: AnalyticsPolicyStatusModel {
        settingsStore.analyticsPolicyStatus(
            buildAnalyticsEnabled: buildAnalyticsEnabled,
            posthogAttached: posthogAttached
        )
    }

    public var sentryReleaseTag: String {
        sentryClient.releaseTag
    }

    public func attachPostHog() {
        posthogAttached = true
        syncConsentToSDK()
    }

    /// Pushes current consent straight to PostHog ONLY once `hasHydratedAnalyticsConsent` is true.
    public func syncConsentToSDK() {
        guard settingsStore.hasHydratedAnalyticsConsent else { return }
        let isGranted = policyStatus.isConsentGranted
        onApplyPostHogOptIn?(isGranted)
        if !isGranted {
            sentryClient.discardPending()
        }
    }

    public func captureEvent(_ event: String, properties: [String: String] = [:]) {
        guard policyStatus.canCapturePosthog else { return }
        _ = postHogClient.capture(event: event, properties: properties)
    }

    /// `timestamp` dates an event that happened earlier, such as one queued by a widget.
    public func captureEvent(
        _ event: String,
        properties: [String: AnalyticsPropertyValue],
        timestamp: Date? = nil
    ) {
        guard policyStatus.canCapturePosthog else { return }
        _ = postHogClient.capture(event: event, properties: properties, timestamp: timestamp)
    }

    /// Captures and flushes an ErrorBoundary or startup error through Sentry strictly if post-hydration consent allows.
    @discardableResult
    public func captureErrorBoundaryFailure(
        _ errorDescription: String,
        context: [String: String] = [:]
    ) async -> Bool {
        guard policyStatus.isSentryEnabled else { return false }
        let accepted = sentryClient.captureError(errorDescription, context: context)
        guard accepted else { return false }
        return await sentryClient.flush()
    }

    public func handleLifecycleState(_ nextState: AppLifecycleStateKind) {
        let step = settingsStore.analyticsLifecycleStep(
            wasBackgrounded: wasBackgrounded,
            nextState: nextState
        )
        wasBackgrounded = step.nowBackgrounded
        if step.emittedEvent == .appOpened {
            sessionStartedAt = now()
            listenedMsAtSessionStart = listenedMsSinceLaunch?() ?? 0
        }
        if let event = step.emittedEvent, policyStatus.canCapturePosthog {
            onCaptureLifecycleEvent?(event)
        }
    }

    public func handleScenePhase(_ phase: ScenePhase) {
        let nextState: AppLifecycleStateKind
        switch phase {
        case .active: nextState = .active
        case .inactive: nextState = .inactive
        case .background: nextState = .background
        @unknown default: nextState = .inactive
        }
        handleLifecycleState(nextState)
    }

    private func sessionProperties(for event: AnalyticsLifecycleEventKind) -> [String: AnalyticsPropertyValue] {
        guard event == .appBackgrounded else { return [:] }
        let durationMs = now().timeIntervalSince(sessionStartedAt) * 1_000
        var properties: [String: AnalyticsPropertyValue] = [
            "session_duration_ms": .int(max(0, Int(durationMs))),
        ]
        if let listenedMsSinceLaunch {
            properties["total_listen_ms"] = .int(max(0, listenedMsSinceLaunch() - listenedMsAtSessionStart))
        }
        return properties
    }
}
