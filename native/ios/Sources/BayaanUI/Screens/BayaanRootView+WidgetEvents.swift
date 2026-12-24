import BayaanCoreModels
import Foundation

extension BayaanWidgetSyncBridge {
    /// Sends the events that widgets queued to analytics. Opted out counts as ready
    /// (`AnalyticsService.ts` `isReadyToCapture`): the queue is emptied and `captureEvent` drops
    /// the events, so none of them is sent after the user opts in again.
    func sendPendingEvents(to analytics: BayaanAnalyticsPolicyCoordinator) {
        isAnalyticsReadyToCapture = {
            analytics.policyStatus.isReadyToCapture
        }
        onWidgetPendingEvent = { event in
            let data = Data(event.propsJson.utf8)
            var props = (try? JSONDecoder().decode([String: AnalyticsPropertyValue].self, from: data)) ?? [:]
            if props["source"] == nil {
                props["source"] = "widget"
            }
            if let completedAt = event.completedAtMs {
                props["completed_at_ms"] = .string(String(completedAt))
            }
            let timestamp = event.completedAtMs.map { Date(timeIntervalSince1970: Double($0) / 1_000) }
            analytics.captureEvent(event.name, properties: props, timestamp: timestamp)
        }
    }
}
