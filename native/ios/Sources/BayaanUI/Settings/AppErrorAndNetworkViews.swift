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
    public let continueHint: String
    /// Opens the app anyway, for a failed React Native import that keeps failing.
    public let onContinue: (() -> Void)?
    /// Whether Settings then still offers the import, which the hint promises.
    private let canImportLater: Bool

    public init(
        message: String,
        title: String? = nil,
        retryLabel: String? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        onRetry: (() -> Void)? = nil,
        onContinue: (() -> Void)? = nil,
        canImportLater: Bool = true
    ) {
        self.canImportLater = canImportLater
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
            engine?.translateLocalized("native:upgrade.continueWithoutOldData", localizeDigits: true) ?? ""
        }, key: "native:upgrade.continueWithoutOldData", fallback: isArabic
            ? "فتح بيان دون البيانات السابقة"
            : "Open Bayaan without the old data")
        self.continueHint = Self.safeText({
            engine?.translateLocalized("native:upgrade.continueHint", localizeDigits: true) ?? ""
        }, key: "native:upgrade.continueHint", fallback: isArabic
            ? "تبقى بياناتك السابقة على هذا الهاتف، ويمكنك استيرادها لاحقًا من الإعدادات > نقل البيانات."
            : "Your old data stays on this phone. You can import it later in Settings > Data Migration.")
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

        // At the largest text sizes the text is taller than the screen.
        ViewThatFits(in: .vertical) {
            content(background: bgColor, text: textColor, secondary: secondaryColor)
            ScrollView {
                content(background: bgColor, text: textColor, secondary: secondaryColor)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(bgColor.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("app-error-screen")
    }

    private func content(background bgColor: Color, text textColor: Color, secondary secondaryColor: Color) -> some View {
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

                if canImportLater {
                    Text(continueHint)
                        .font(.footnote)
                        .foregroundStyle(secondaryColor)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .padding(.horizontal, 32)
        .padding(.top, 64)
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

    /// Surfaces a failed import of the React Native data. It can always be tried again.
    public func captureUpgradeFailure(message: String) {
        isBootstrapFailure = true
        activeErrorMessage = message
    }

    /// Closes the error screen because the app opens anyway.
    public func clearFailure() {
        isBootstrapFailure = false
        activeErrorMessage = nil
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
