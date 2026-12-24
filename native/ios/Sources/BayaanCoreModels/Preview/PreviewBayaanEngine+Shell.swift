import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func shellPrimaryTabs() -> [PrimaryTabSpecModel] {
        [
            PrimaryTabSpecModel(index: 0, id: .home, routeName: "(a.home)", labelI18nKey: "tabs.home", role: nil),
            PrimaryTabSpecModel(index: 1, id: .surahs, routeName: "(b.surahs)", labelI18nKey: "tabs.surahs", role: nil),
            PrimaryTabSpecModel(index: 2, id: .search, routeName: "(b.search)", labelI18nKey: "tabs.search", role: "search"),
            PrimaryTabSpecModel(index: 3, id: .collection, routeName: "(c.collection)", labelI18nKey: "tabs.collection", role: nil),
            PrimaryTabSpecModel(index: 4, id: .settings, routeName: "(d.settings)", labelI18nKey: "tabs.settings", role: nil),
        ]
    }

    public func shellHifzTabEnabled() -> Bool { false }

    public func shellIsForbiddenRoute(_ path: String) -> Bool {
        let lower = path.lowercased()
        return lower.contains("hifz") || lower.contains("khatma")
    }

    public func shellRegisteredSheets() -> [RegisteredSheetSpecModel] { [] }

    public func shellClassifySheetId(_: String) -> SheetClassificationModel { .unknown }

    public func parseDeepLink(_ rawUrl: String) throws -> ParsedDeepLinkModel {
        try parseDeepLinkWithContext(rawUrl, isInitial: true)
    }

    public func parseDeepLinkWithContext(_ rawUrl: String, isInitial _: Bool) throws -> ParsedDeepLinkModel {
        ParsedDeepLinkModel(
            route: .player,
            pattern: .player,
            source: .customScheme,
            canonicalUrl: rawUrl,
            isDevOnly: false,
            reusesSingleMushafInstance: false,
            cancelsColdMushafRestore: true
        )
    }

    public func rewriteWarmNativeIntent(path: String, isInitial _: Bool) -> String { path }

    public func buildDeepLinkUrl(_: DeepLinkRouteModel) -> String { "bayaan://player" }

    public func buildUniversalLinkUrl(_: DeepLinkRouteModel) -> String? { nil }

    public func parseWidgetCommand(_: String) throws -> WidgetCommandModel {
        .setPlayback(playing: true)
    }

    public func planWidgetCommandDrain(
        commandsJson _: String,
        nowMs _: Int64,
        maxAgeMs _: Int64?
    ) -> WidgetCommandDrainPlanModel {
        WidgetCommandDrainPlanModel(commands: [], handledThroughMs: 0, staleDropped: 0, forceContinueListeningReload: false)
    }
}
#endif
