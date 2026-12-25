import BayaanCoreModels
import BayaanUI
import SwiftUI
import UIKit

@MainActor
enum Probe {
    static func value(_ name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static let name = value("-lab") ?? "real"
    static let flags = Set(name.split(separator: "+").map(String.init))

    static func stacks() -> String {
        var found: [String] = []
        func walk(_ controller: UIViewController, _ depth: Int) {
            if let stack = controller as? UINavigationController {
                found.append("\(stack.viewControllers.count) page(s)\(stack.viewIfLoaded?.window == nil ? " offscreen" : "")")
            }
            controller.children.forEach { walk($0, depth + 1) }
            if let presented = controller.presentedViewController {
                found.append("presents \(type(of: presented))")
                walk(presented, depth + 1)
            }
        }
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            scene.windows.compactMap(\.rootViewController).forEach { walk($0, 0) }
        }
        return found.isEmpty ? "no stack" : found.joined(separator: ", ")
    }

    static func log(_ step: String) {
        print("LAB \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone") \(name) | \(step): \(stacks())")
        fflush(stdout)
    }

    static func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}

@main
struct LabApp: App {
    var body: some Scene {
        WindowGroup {
            if Probe.flags.contains("real") { RealRoot() } else { ReplicaRoot() }
        }
    }
}

<<<<<<< Updated upstream
/// The root view makes its own stores when it gets none, anew each time it is built. In the lab that never
/// came to rest, so they are made once here, as the app does.
@MainActor
final class RealStores {
    static let shared = RealStores()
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

struct RealRoot: View {
    private let stores = RealStores.shared
    @State private var link: BayaanDeepLinkDestination? = Probe.flags.contains("cold") ? .adhkar() : nil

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
            analyticsCoordinator: stores.analytics,
=======
/// The objects the app creates once and hands to its root view.
@MainActor
final class Runtime {
    let engine = PreviewBayaanEngine()
    let settingsStore: AppSettingsStore
    let collectionStore: UserCollectionStore
    let downloadExecutor: BayaanDownloadExecutor
    let player: BayaanAudioPlayer
    let networkMonitor: NetworkStatusMonitor
    let widgetSyncBridge: BayaanWidgetSyncBridge
    let carController: BayaanCarSnapshotController
    let analytics: BayaanAnalyticsPolicyCoordinator

    init() {
        settingsStore = AppSettingsStore(engine: engine)
        collectionStore = UserCollectionStore(engine: engine)
        downloadExecutor = BayaanDownloadExecutor(engine: engine)
        player = BayaanAudioPlayer(engine: engine, backend: nil, downloadExecutor: downloadExecutor)
        networkMonitor = NetworkStatusMonitor(engine: engine, autoStart: false)
        widgetSyncBridge = BayaanWidgetSyncBridge(engine: engine, player: player, collectionStore: collectionStore)
        carController = BayaanCarSnapshotController(engine: engine, player: player)
        analytics = BayaanAnalyticsPolicyCoordinator(settingsStore: settingsStore)
    }
}

@MainActor
enum Count { static var bodies = 0 }

struct RealRoot: View {
    @State private var runtime = Runtime()
    @State private var link: BayaanDeepLinkDestination? = Probe.flags.contains("cold") ? .adhkar() : nil

    var body: some View {
        let _ = (Count.bodies += 1)
        BayaanRootView(
            engine: runtime.engine,
            player: runtime.player,
            networkMonitor: runtime.networkMonitor,
            settingsStore: runtime.settingsStore,
            collectionStore: runtime.collectionStore,
            downloadExecutor: runtime.downloadExecutor,
            widgetSyncBridge: runtime.widgetSyncBridge,
            carController: runtime.carController,
            analyticsCoordinator: runtime.analytics,
>>>>>>> Stashed changes
            pendingDeepLink: $link
        )
        .task {
            await Probe.pause(5)
<<<<<<< Updated upstream
            Probe.log("5 s after the start")
            await open(.adhkar(), "the Adhkar hub, 2 pages")
            await open(.collection, "Collection")
            await open(.adhkar(category: "morning-adhkar"), "a category above the hub, 3 pages")
            await open(.reciter(slug: "browse"), "all reciters, 2 pages")
            await open(.reciter(slug: "mishary-alafasi"), "a reciter, 2 pages")
=======
            Probe.log("5 s after the start, \(Count.bodies) builds")
            link = .home
            await Probe.pause(1.5)
            link = .adhkar()
            for wait in [0.1, 0.4, 2.5] {
                await Probe.pause(wait)
                Probe.log("\(wait) s later, link to Adhkar")
            }
            link = .collection
            await Probe.pause(2)
            Probe.log("Collection")
            link = .reciter(slug: "mishary-alafasi")
            await Probe.pause(3)
            Probe.log("3 s after a link to a reciter, \(Count.bodies) builds")
>>>>>>> Stashed changes
            print("LAB PICTURE"); fflush(stdout)
            await Probe.pause(4)
            exit(0)
        }
<<<<<<< Updated upstream
    }

    private func open(_ destination: BayaanDeepLinkDestination, _ name: String) async {
        link = destination
        await Probe.pause(0.1)
        Probe.log("0.1 s after: \(name)")
        await Probe.pause(0.4)
        Probe.log("0.5 s after: \(name)")
        await Probe.pause(2.5)
        Probe.log("3 s after: \(name)")
=======
>>>>>>> Stashed changes
    }
}

struct Page: Hashable { let number: Int }

struct Detail: View {
    let page: Page
    @State private var next: Page?
    var body: some View {
        Text("page \(page.number)")
            .when(Probe.flags.contains("nested")) { view in
                view.navigationDestination(item: $next) { Text("page above \($0.number)") }
            }
            .task {
<<<<<<< Updated upstream
                guard Probe.flags.contains("deep") else { return }
                await Probe.pause(0.7)
                next = Page(number: page.number + 100)
=======
                guard Probe.flags.contains("push") else { return }
                await Probe.pause(0.6)
                next = Page(number: 99)
>>>>>>> Stashed changes
            }
    }
}

extension View {
    @ViewBuilder
    func when<Changed: View>(_ condition: Bool, _ change: (Self) -> Changed) -> some View {
        if condition { change(self) } else { self }
    }
}

struct Ready<Item: Hashable & Sendable, Destination: View>: ViewModifier {
    @Binding var item: Item?
    let destination: (Item) -> Destination
    @State private var isStackReady = false

    func body(content: Content) -> some View {
        let isReady = isStackReady
        _ = item
        return content
            .navigationDestination(
                item: Binding(get: { isReady ? item : nil }, set: { next in if isReady { item = next } }),
                destination: destination
            )
            .task {
                guard !isStackReady else { return }
                try? await Task.sleep(for: .milliseconds(50))
                if !Task.isCancelled { isStackReady = true }
            }
    }
}

struct ReplicaRoot: View {
    private let flags = Probe.flags
    @State private var tab = "home"
    @State private var visited: Set<String> = ["home"]
    @State private var route: Page?
    @State private var path: [Page] = []
    @State private var anyPath = NavigationPath()

    var body: some View {
        Group {
            if flags.contains("geo") {
                GeometryReader { proxy in shell(width: proxy.size.width) }
            } else {
                shell(width: 1000)
            }
        }
        .task {
            if flags.contains("cold") { open(9) }
            await Probe.pause(2.5)
            Probe.log("start")
            close()
            await Probe.pause(1)
            open(1)
            await Probe.pause(1.5)
            Probe.log("opened")
            close()
            await Probe.pause(1.5)
            Probe.log("closed")
            tab = "surahs"
            visited.insert("surahs")
            await Probe.pause(1)
            open(2)
            tab = "home"
            await Probe.pause(1.5)
            Probe.log("opened from another tab")
            exit(0)
        }
    }

    private func open(_ number: Int) {
        if flags.contains("anypath") {
            anyPath = NavigationPath([Page(number: number)])
        } else if flags.contains("path") {
            path = [Page(number: number)]
        } else {
            route = Page(number: number)
        }
    }

    private func close() {
        path = []
        anyPath = NavigationPath()
        route = nil
    }

    private func shell(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Text("sidebar").frame(width: 200)
            if flags.contains("zstack") {
                ZStack {
                    ForEach(["home", "surahs"].filter { $0 == tab || visited.contains($0) }, id: \.self) { shown in
                        stack(for: shown)
                            .when(flags.contains("id")) { $0.id("tab-\(shown)") }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .when(flags.contains("opacity")) { $0.opacity(tab == shown ? 1 : 0) }
                            .when(flags.contains("hits")) { $0.allowsHitTesting(tab == shown) }
                            .when(flags.contains("a11y")) { $0.accessibilityHidden(tab != shown) }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                stack(for: tab).id("tab-\(tab)").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func stack(for shown: String) -> some View {
        if flags.contains("anypath"), shown == "home" {
            NavigationStack(path: $anyPath) {
                first(shown).navigationDestination(for: Page.self) { Detail(page: $0) }
            }
        } else if flags.contains("path"), shown == "home" {
            NavigationStack(path: $path) {
                first(shown).navigationDestination(for: Page.self) { Detail(page: $0) }
            }
        } else {
            NavigationStack { first(shown) }
        }
    }

    @ViewBuilder
    private func first(_ shown: String) -> some View {
        let screen = Group {
            if flags.contains("geocontent") {
                GeometryReader { _ in ScrollView { LazyVStack { Text("first screen of \(shown)") } } }
            } else {
                Text("first screen of \(shown)")
            }
        }
        .when(flags.contains("bar")) { $0.toolbar(.hidden, for: .navigationBar) }
        if shown != "home" || flags.contains("path") || flags.contains("anypath") {
            screen
        } else if flags.contains("ready") {
            screen.modifier(Ready(item: $route, destination: { Detail(page: $0) }))
        } else {
            screen.navigationDestination(item: $route) { Detail(page: $0) }
        }
    }
}
