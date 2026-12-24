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
            var props: [String: String] = ["source": "widget"]
            if let data = event.propsJson.data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            {
                for (k, v) in dict {
                    props[k] = String(describing: v)
                }
            }
            if let completedAt = event.completedAtMs {
                props["completed_at_ms"] = String(completedAt)
            }
            analytics.captureEvent(event.name, properties: props)
        }
    }
}
