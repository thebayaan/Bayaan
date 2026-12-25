import BayaanCoreModels
import BayaanUI
import SwiftUI
import UIKit

/// Tells how many pages each stack on the screen has, from the inside.
@MainActor
enum LabProbe {
    static func run() async {
        guard LabFlags.on("probe") else { return }
        try? await Task.sleep(for: .seconds(2.5))
        if LabFlags.on("open") {
            NotificationCenter.default.post(name: Notification.Name("lab.open"), object: nil)
        }
        try? await Task.sleep(for: .seconds(2.5))
        print("LAB pages \(stacks()) | \(LabFlags.summary)")
        print("LAB END")
        fflush(stdout)
    }

    private static func stacks() -> String {
        var found: [String] = []
        func walk(_ controller: UIViewController) {
            if let stack = controller as? UINavigationController {
                found.append("\(stack.viewControllers.count)\(stack.viewIfLoaded?.window == nil ? " offscreen" : "")")
            }
            controller.children.forEach { walk($0) }
            if let presented = controller.presentedViewController, presented.presentingViewController === controller {
                found.append("presents \(type(of: presented))")
                walk(presented)
            }
        }
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            scene.windows.compactMap(\.rootViewController).forEach { walk($0) }
        }
        return found.isEmpty ? "none" : found.joined(separator: ", ")
    }
}

/// The smallest stack, in the window of the real app.
struct LabPlainStack: View {
    @State private var path: [Int] = []

    var body: some View {
        HStack(spacing: 0) {
            Text(verbatim: "sidebar").frame(width: 200)
            ZStack {
                NavigationStack(path: $path) {
                    Text(verbatim: "home").navigationDestination(for: Int.self) { number in
                        Text(verbatim: "page \(number)")
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("lab.open"))) { _ in
            path = [1]
        }
    }
}

@MainActor
final class LabPreviewStores {
    static let shared = LabPreviewStores()
    let engine = PreviewBayaanEngine()
    let settings: AppSettingsStore
    let collection: UserCollectionStore
    let downloads: BayaanDownloadExecutor
    let player: BayaanAudioPlayer
    let widgets: BayaanWidgetSyncBridge
    let car: BayaanCarSnapshotController
    let analytics: BayaanAnalyticsPolicyCoordinator
    let network: NetworkStatusMonitor

    private init() {
        settings = AppSettingsStore(engine: engine)
        collection = UserCollectionStore(engine: engine)
        downloads = BayaanDownloadExecutor(engine: engine)
        player = BayaanAudioPlayer(engine: engine, downloadExecutor: downloads)
        widgets = BayaanWidgetSyncBridge(engine: engine, player: player, collectionStore: collection)
        car = BayaanCarSnapshotController(engine: engine, player: player)
        analytics = BayaanAnalyticsPolicyCoordinator(settingsStore: settings)
        network = NetworkStatusMonitor(engine: engine, autoStart: false)
    }
}

/// The root view on the empty engine, in the window of the real app.
struct LabPreviewRoot: View {
    private let stores = LabPreviewStores.shared

    var body: some View {
        BayaanRootView(
            engine: stores.engine,
            player: stores.player,
            networkMonitor: stores.network,
            settingsStore: stores.settings,
            collectionStore: stores.collection,
            downloadExecutor: stores.downloads,
            widgetSyncBridge: stores.widgets,
            carController: stores.car,
            analyticsCoordinator: stores.analytics
        )
    }
}

/// The root view on the real engine, with nothing around it.
struct LabAppRoot: View {
    let coordinator: BayaanAppCoordinator
    let runtime: BayaanAppCoordinator.LiveRuntime

    var body: some View {
        if LabFlags.on("bare") {
            BayaanRootView(
                engine: runtime.engine,
                audioBackend: runtime.audioBackend,
                player: runtime.player,
                networkMonitor: runtime.networkMonitor,
                slots: coordinator.makeScreenSlots(for: runtime),
                settingsStore: runtime.settingsStore,
                collectionStore: runtime.collectionStore,
                downloadExecutor: runtime.downloadExecutor,
                studyService: runtime.mushafStudyDataSource,
                hifzController: runtime.hifzController,
                widgetSyncBridge: runtime.widgetSyncBridge,
                carController: runtime.carController,
                analyticsCoordinator: runtime.analyticsCoordinator,
                hifzTabEnabled: runtime.engine.shellHifzTabEnabled()
            )
        } else {
            BayaanRootView(
                engine: runtime.engine,
                player: runtime.player,
                networkMonitor: runtime.networkMonitor,
                settingsStore: runtime.settingsStore,
                collectionStore: runtime.collectionStore,
                downloadExecutor: runtime.downloadExecutor,
                widgetSyncBridge: runtime.widgetSyncBridge,
                carController: runtime.carController,
                analyticsCoordinator: runtime.analyticsCoordinator
            )
        }
    }
}
