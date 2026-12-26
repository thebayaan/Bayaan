import Foundation

public struct AnalyticsPolicyStatusModel: Hashable, Codable, Sendable {
    public let isConsentGranted: Bool
    public let canCapturePosthog: Bool
    public let isReadyToCapture: Bool
    public let isSentryEnabled: Bool

    public init(
        isConsentGranted: Bool,
        canCapturePosthog: Bool,
        isReadyToCapture: Bool,
        isSentryEnabled: Bool
    ) {
        self.isConsentGranted = isConsentGranted
        self.canCapturePosthog = canCapturePosthog
        self.isReadyToCapture = isReadyToCapture
        self.isSentryEnabled = isSentryEnabled
    }
}

public enum AppLifecycleStateKind: String, Hashable, Codable, Sendable {
    case active
    case inactive
    case background
}

public enum AnalyticsLifecycleEventKind: String, Hashable, Codable, Sendable {
    case appOpened
    case appBackgrounded
}

public struct AnalyticsLifecycleStepModel: Hashable, Codable, Sendable {
    public let nowBackgrounded: Bool
    public let emittedEvent: AnalyticsLifecycleEventKind?

    public init(nowBackgrounded: Bool, emittedEvent: AnalyticsLifecycleEventKind?) {
        self.nowBackgrounded = nowBackgrounded
        self.emittedEvent = emittedEvent
    }
}

public struct TelemetryConfigModel: Hashable, Codable, Sendable {
    public let posthogHost: String
    public let posthogFlushAt: UInt32
    public let posthogFlushIntervalMs: UInt64
    public let posthogPlatform: String
    public let sentryTracesSampleRate: Double
    public let sentryAutoSessionTracking: Bool
    public let analyticsConsentStorageKey: String
    public let analyticsOptOutDefault: Bool
    public let errorBoundaryMaxSessionRetries: UInt32

    public init(
        posthogHost: String,
        posthogFlushAt: UInt32,
        posthogFlushIntervalMs: UInt64,
        posthogPlatform: String,
        sentryTracesSampleRate: Double,
        sentryAutoSessionTracking: Bool,
        analyticsConsentStorageKey: String,
        analyticsOptOutDefault: Bool,
        errorBoundaryMaxSessionRetries: UInt32
    ) {
        self.posthogHost = posthogHost
        self.posthogFlushAt = posthogFlushAt
        self.posthogFlushIntervalMs = posthogFlushIntervalMs
        self.posthogPlatform = posthogPlatform
        self.sentryTracesSampleRate = sentryTracesSampleRate
        self.sentryAutoSessionTracking = sentryAutoSessionTracking
        self.analyticsConsentStorageKey = analyticsConsentStorageKey
        self.analyticsOptOutDefault = analyticsOptOutDefault
        self.errorBoundaryMaxSessionRetries = errorBoundaryMaxSessionRetries
    }
}
