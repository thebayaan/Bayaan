import Foundation

/// Tabs, sheets and deep links.
public protocol BayaanShellBridge: AnyObject, Sendable {
    func shellPrimaryTabs() -> [PrimaryTabSpecModel]

    func shellHifzTabEnabled() -> Bool

    func shellIsForbiddenRoute(_ path: String) -> Bool

    func shellRegisteredSheets() -> [RegisteredSheetSpecModel]

    func shellClassifySheetId(_ wireId: String) -> SheetClassificationModel

    func parseDeepLink(_ rawUrl: String) throws -> ParsedDeepLinkModel

    func parseDeepLinkWithContext(_ rawUrl: String, isInitial: Bool) throws -> ParsedDeepLinkModel

    func rewriteWarmNativeIntent(path: String, isInitial: Bool) -> String

    func buildDeepLinkUrl(_ route: DeepLinkRouteModel) -> String

    func buildUniversalLinkUrl(_ route: DeepLinkRouteModel) -> String?

    func parseWidgetCommand(_ raw: String) throws -> WidgetCommandModel

    func planWidgetCommandDrain(
        commandsJson: String,
        nowMs: Int64,
        maxAgeMs: Int64?
    ) -> WidgetCommandDrainPlanModel
}
