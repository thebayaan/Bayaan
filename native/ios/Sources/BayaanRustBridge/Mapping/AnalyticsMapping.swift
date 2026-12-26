import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiAnalyticsPolicyStatus {
    func toCoreModel() -> BayaanCoreModels.AnalyticsPolicyStatusModel {
        BayaanCoreModels.AnalyticsPolicyStatusModel(
            isConsentGranted: isConsentGranted,
            canCapturePosthog: canCapturePosthog,
            isReadyToCapture: isReadyToCapture,
            isSentryEnabled: isSentryEnabled
        )
    }
}

extension BayaanCoreModels.AppLifecycleStateKind {
    func toFfi() -> BayaanFFI.FfiAppLifecycleState {
        switch self {
        case .active: return .active
        case .inactive: return .inactive
        case .background: return .background
        }
    }
}

extension BayaanFFI.FfiAnalyticsLifecycleStep {
    func toCoreModel() -> BayaanCoreModels.AnalyticsLifecycleStepModel {
        let mapped: BayaanCoreModels.AnalyticsLifecycleEventKind? = emittedEvent.map {
            switch $0 {
            case .appOpened: return .appOpened
            case .appBackgrounded: return .appBackgrounded
            }
        }
        return BayaanCoreModels.AnalyticsLifecycleStepModel(
            nowBackgrounded: nowBackgrounded,
            emittedEvent: mapped
        )
    }
}

extension BayaanFFI.FfiTelemetryConfig {
    func toCoreModel() -> BayaanCoreModels.TelemetryConfigModel {
        BayaanCoreModels.TelemetryConfigModel(
            posthogHost: posthogHost,
            posthogFlushAt: posthogFlushAt,
            posthogFlushIntervalMs: posthogFlushIntervalMs,
            posthogPlatform: posthogPlatform,
            sentryTracesSampleRate: sentryTracesSampleRate,
            sentryAutoSessionTracking: sentryAutoSessionTracking,
            analyticsConsentStorageKey: analyticsConsentStorageKey,
            analyticsOptOutDefault: analyticsOptOutDefault,
            errorBoundaryMaxSessionRetries: errorBoundaryMaxSessionRetries
        )
    }
}
