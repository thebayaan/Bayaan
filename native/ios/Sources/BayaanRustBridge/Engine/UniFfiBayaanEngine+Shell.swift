import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func shellPrimaryTabs() -> [BayaanCoreModels.PrimaryTabSpecModel] {
        rawEngine.shellPrimaryTabs().map { $0.toCoreModel() }
    }

    public func shellHifzTabEnabled() -> Bool {
        rawEngine.shellHifzTabEnabled()
    }

    public func shellIsForbiddenRoute(_ path: String) -> Bool {
        rawEngine.shellIsForbiddenRoute(path: path)
    }

    public func shellRegisteredSheets() -> [BayaanCoreModels.RegisteredSheetSpecModel] {
        rawEngine.shellRegisteredSheets().map { $0.toCoreModel() }
    }

    public func shellClassifySheetId(_ wireId: String) -> BayaanCoreModels.SheetClassificationModel {
        rawEngine.shellClassifySheetId(wireId: wireId).toCoreModel()
    }

    public func parseDeepLink(_ rawUrl: String) throws -> BayaanCoreModels.ParsedDeepLinkModel {
        try mapError { try rawEngine.parseDeepLink(rawUrl: rawUrl).toCoreModel() }
    }

    public func parseDeepLinkWithContext(
        _ rawUrl: String,
        isInitial: Bool
    ) throws -> BayaanCoreModels.ParsedDeepLinkModel {
        try mapError {
            try rawEngine.parseDeepLinkWithContext(rawUrl: rawUrl, isInitial: isInitial).toCoreModel()
        }
    }

    public func rewriteWarmNativeIntent(path: String, isInitial: Bool) -> String {
        rawEngine.rewriteWarmNativeIntent(path: path, isInitial: isInitial)
    }

    public func buildDeepLinkUrl(_ route: BayaanCoreModels.DeepLinkRouteModel) -> String {
        rawEngine.buildDeepLinkUrl(route: route.toFfi())
    }

    public func buildUniversalLinkUrl(_ route: BayaanCoreModels.DeepLinkRouteModel) -> String? {
        rawEngine.buildUniversalLinkUrl(route: route.toFfi())
    }

    public func parseWidgetCommand(_ raw: String) throws -> BayaanCoreModels.WidgetCommandModel {
        try mapError { try rawEngine.parseWidgetCommand(raw: raw).toCoreModel() }
    }

    public func planWidgetCommandDrain(
        commandsJson: String,
        nowMs: Int64,
        maxAgeMs: Int64?
    ) -> BayaanCoreModels.WidgetCommandDrainPlanModel {
        rawEngine.planWidgetCommandDrain(
            commandsJson: commandsJson,
            nowMs: nowMs,
            maxAgeMs: maxAgeMs
        ).toCoreModel()
    }
}
