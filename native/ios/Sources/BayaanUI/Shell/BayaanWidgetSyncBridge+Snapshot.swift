import BayaanCoreModels
import Foundation
#if os(iOS) && canImport(WidgetKit)
import WidgetKit
#endif

extension BayaanWidgetSyncBridge {
    nonisolated static func buildPersistAndReloadOffMain(
        engine: any BayaanEngineProtocol,
        suiteName: String,
        overrideContainerURL: URL?,
        configuredPlaySurahControlId: UInt16?,
        adhkarFeatureEnabled: Bool,
        bedtimeFeatureEnabled: Bool,
        written: WrittenDocuments,
        reload: ReloadRequest,
        time: LocalTimeContext
    ) -> OffMainSnapshotSyncResult? {
        let dir = resolveWidgetsDirectory(
            suiteName: suiteName,
            overrideContainerURL: overrideContainerURL
        )
        let cachedArtwork = scanCachedArtworkOffMain(in: dir)
        let options = WidgetSnapshotOptionsModel(
            cachedSurahArtworkIds: cachedArtwork.surahIds,
            cachedReciterArtworkIds: cachedArtwork.reciterIds,
            configuredPlaySurahControlId: configuredPlaySurahControlId,
            adhkarFeatureEnabled: adhkarFeatureEnabled,
            bedtimeFeatureEnabled: bedtimeFeatureEnabled,
            lastReadOpeningTextOverride: nil
        )
        guard let snapshot = try? engine.buildWidgetSnapshotWithOptions(time: time, options: options) else {
            return nil
        }

        // An engine without the typed documents gives nothing to compare.
        let bundle = snapshot.bundle
        let everyKind = Set(snapshot.coveredIosWidgets)
        let snapshotKinds = bundle.map {
            WidgetChangeDetector.changedKinds(from: written.snapshot, to: $0.snapshot)
        } ?? everyKind
        let contentKinds = bundle.map {
            WidgetChangeDetector.changedKinds(from: written.content, to: $0.content)
        } ?? everyKind
        let catalogKinds = bundle.map {
            WidgetChangeDetector.changedKinds(from: written.catalog, to: $0.catalog)
        } ?? everyKind

        var nowWritten = written
        var kinds = reload.kinds
        var didWrite = false

        if let dir {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            // A requested reload also needs a fresh `generatedAt`: it replaces the play or pause that
            // a tapped widget shows until the command is handled.
            if !snapshotKinds.isEmpty || !reload.isEmpty,
               writeDocument(snapshot.snapshotJson, to: BayaanWidgetAppGroup.snapshotFilename, in: dir)
            {
                nowWritten.snapshot = bundle?.snapshot
                kinds.formUnion(snapshotKinds)
                didWrite = true
            }
            if !contentKinds.isEmpty,
               writeDocument(snapshot.contentJson, to: BayaanWidgetAppGroup.contentFilename, in: dir)
            {
                nowWritten.content = bundle?.content
                kinds.formUnion(contentKinds)
                didWrite = true
            }
            if !catalogKinds.isEmpty,
               writeDocument(snapshot.catalogJson, to: BayaanWidgetAppGroup.catalogFilename, in: dir)
            {
                nowWritten.catalog = bundle?.catalog
                kinds.formUnion(catalogKinds)
                didWrite = true
            }
        }

        // Trigger WidgetKit & ControlCenter reloads via Rust's exact cascade table.
        if reload.all {
            reloadAllWidgetTimelinesOffMain()
        } else if !kinds.isEmpty {
            let plan = engine.widgetExpandReloadCascades(kinds: Array(kinds))
            reloadWidgetCascadeOffMain(plan)
        }

        return OffMainSnapshotSyncResult(snapshot: snapshot, written: nowWritten, didWrite: didWrite)
    }

    private nonisolated static func writeDocument(_ json: String, to filename: String, in dir: URL) -> Bool {
        !json.isEmpty && writeAtomicallyOffMain(json, to: dir.appendingPathComponent(filename))
    }

    // MARK: - WidgetKit & ControlCenter Timeline Reloads

    private func reloadWidgetCascade(_ plan: WidgetReloadCascadePlanModel) {
        Self.reloadWidgetCascadeOffMain(plan)
    }

    private nonisolated static func reloadWidgetCascadeOffMain(_ plan: WidgetReloadCascadePlanModel) {
        #if os(iOS) && canImport(WidgetKit)
        for kind in plan.widgets {
            WidgetCenter.shared.reloadTimelines(ofKind: kind.wireKind)
        }
        if #available(iOS 18.0, *) {
            for controlKind in plan.controlWidgets {
                ControlCenter.shared.reloadControls(ofKind: controlKind)
            }
        }
        #else
        _ = plan
        #endif
    }

    public func reloadAllWidgetTimelines() {
        Self.reloadAllWidgetTimelinesOffMain()
    }

    private nonisolated static func reloadAllWidgetTimelinesOffMain() {
        #if os(iOS) && canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        if #available(iOS 18.0, *) {
            ControlCenter.shared.reloadAllControls()
        }
        #endif
    }
}
