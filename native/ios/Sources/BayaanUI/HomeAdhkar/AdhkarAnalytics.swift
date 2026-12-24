import Foundation

/// The adhkar events of `services/analytics/events.ts` that these screens send.
enum AdhkarAnalyticsEvent: Equatable {
    case listOpened(superCategoryId: String, title: String)
    case tasbeehCompleted(dhikrId: String, targetCount: Int)

    var name: String {
        switch self {
        case .listOpened: return "adhkar_session_started"
        case .tasbeehCompleted: return "tasbeeh_completed"
        }
    }

    var properties: [String: AnalyticsPropertyValue] {
        switch self {
        case let .listOpened(superCategoryId, title):
            return ["category": .string(title.isEmpty ? superCategoryId : title)]
        case let .tasbeehCompleted(dhikrId, targetCount):
            return ["category": .string(dhikrId), "count": .int(targetCount)]
        }
    }
}

extension BayaanAnalyticsPolicyCoordinator {
    func captureAdhkar(_ event: AdhkarAnalyticsEvent) {
        captureEvent(event.name, properties: event.properties)
    }
}
