"""Puts the probe and the switches of the lab into this checkout. Only the lab job runs it."""
import shutil
from pathlib import Path

here = Path(__file__).parent
ios = here.parents[1] / "ios"
screens = "Sources/BayaanUI/Screens/"


def change(name, *pairs):
    path = ios / name
    text = path.read_text()
    for old, new in pairs:
        assert text.count(old) == 1, (name, old[:80], text.count(old))
        text = text.replace(old, new)
    path.write_text(text)


def wrap(name, start, end, before, after):
    """Puts `before` in front of `start` and `after` in front of the next `end`."""
    path = ios / name
    text = path.read_text()
    assert text.count(start) == 1, (name, start[:80], text.count(start))
    first = text.index(start)
    last = text.index(end, first)
    path.write_text(text[:first] + before + text[first:last] + after + text[last:])


shutil.copy(here / "LabProbe.swift", ios / "BayaanApp/LabProbe.swift")
shutil.copy(here / "LabFlags.swift", ios / "Sources/BayaanUI/LabFlags.swift")

change(
    "BayaanApp/BayaanAppMain.swift",
    (
        "    var body: some View {\n        #if os(iOS)\n        // A root view there could take a link from the window that stays.\n",
        """    var body: some View {
        labContent.task { await LabProbe.run() }
    }

    @ViewBuilder
    private var labContent: some View {
        if LabFlags.on("plain") {
            LabPlainStack()
        } else if LabFlags.on("preview") {
            LabPreviewRoot()
        } else if LabFlags.on("labargs") || LabFlags.on("bare"), let runtime = coordinator.runtime {
            LabAppRoot(coordinator: coordinator, runtime: runtime)
        } else {
            originalBody
        }
    }

    @ViewBuilder
    private var originalBody: some View {
        #if os(iOS)
        // A root view there could take a link from the window that stays.
""",
    ),
    (
        "        let token = UniFfiBayaanEngine.makeCancellationToken()\n        let analytics = runtime?.analyticsCoordinator\n        let task = Task.detached(priority: .userInitiated) {\n",
        "        if LabFlags.on(\"nohydrate\") { return }\n        let token = UniFfiBayaanEngine.makeCancellationToken()\n        let analytics = runtime?.analyticsCoordinator\n        let task = Task.detached(priority: .userInitiated) {\n",
    ),
)
change(
    screens + "RootHomeStack.swift",
    (
        "        NavigationStack(path: $path) {\n            root.navigationDestination(for: RootHomePage.self, destination: page)\n        }\n",
        """        let _ = LabFlags.count("stack", "path \\(path.count), asked \\(askedPages.count)")
        NavigationStack(path: $path) {
            root.navigationDestination(for: RootHomePage.self) { asked in
                let _ = LabFlags.count("page")
                page(asked)
            }
        }
""",
    ),
    ("            if path != asked { path = asked }\n", "            LabFlags.count(\"asked\", \"\\(asked.count)\")\n            if path != asked { path = asked }\n"),
    ("            // Back was pressed or swiped.\n", "            LabFlags.count(\"path\", \"\\(shown.count)\")\n"),
)
change(
    screens + "HomeView.swift",
    (
        "    public var body: some View {\n        GeometryReader { proxy in\n            let width = proxy.size.width\n",
        "    public var body: some View {\n        let _ = LabFlags.count(\"home\")\n        GeometryReader { proxy in\n            let width = proxy.size.width\n",
    ),
)
change(
    screens + "BayaanRootView+TabContent.swift",
    (
        "        RootHomeStack(route: $homeRoute, reciter: $reciterAboveHomeRoute) {\n            tabScreen(for: .home, windowWidth: windowWidth, isTabletShell: isTabletShell)\n        } page: { page in\n            switch page {\n",
        """        RootHomeStack(route: $homeRoute, reciter: $reciterAboveHomeRoute) {
            if LabFlags.on("texthome") {
                Text(verbatim: "home")
            } else {
                tabScreen(for: .home, windowWidth: windowWidth, isTabletShell: isTabletShell)
            }
        } page: { page in
            if LabFlags.on("textpage") {
                Text(verbatim: "page")
            } else {
            switch page {
""",
    ),
    (
        "            case let .reciter(push):\n                reciterPage(push)\n            }\n        }\n    }\n\n    @ViewBuilder\n    private func tabScreen(",
        "            case let .reciter(push):\n                reciterPage(push)\n            }\n            }\n        }\n    }\n\n    @ViewBuilder\n    private func tabScreen(",
    ),
)
change(
    screens + "BayaanRootView+Shells.swift",
    (
        "    func tabletShell(width: CGFloat, theme: BayaanTheme) -> some View {\n        _ = theme\n",
        """    func labTabletShell(width: CGFloat, theme: BayaanTheme) -> some View {
        Group {
            if LabFlags.on("homeonly") {
                homeStack(windowWidth: width, isTabletShell: true)
            } else if LabFlags.on("tabview") {
                HStack(spacing: 0) {
                    tabletSidebar(width: width)
                    TabView(selection: $selectedTab) {
                        ForEach(activeTabs, id: \\.self) { tab in
                            tabletStack(for: tab, width: width)
                                .id(tabletStackID(for: tab))
                                .toolbar(.hidden, for: .tabBar)
                                .tag(tab)
                        }
                    }
                }
            } else {
                tabletShell(width: width, theme: theme)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("lab.open"))) { _ in
            homeRoute = .adhkar(categoryId: nil, dhikrId: nil, openSaved: false)
            LabFlags.count("route set")
        }
    }

    func tabletShell(width: CGFloat, theme: BayaanTheme) -> some View {
        _ = theme
""",
    ),
)
change(
    screens + "BayaanRootView+Lifecycle.swift",
    (
        "        withRootLifecycleAndSheets(\n            withRootSettingsSync(theme: activeTheme, content: content)\n        )\n",
        "        labRootModals(theme: activeTheme, content: content)\n",
    ),
    (
        "        let withMushaf = withMushafPresentation(base)\n        let withSheets = withMushaf\n",
        "        let withMushaf = labMushaf(base)\n        let withSheets = labSheets(withMushaf)\n        let withChromeSync = withSheets\n",
    ),
    (
        """            .modifier(rootSheetHost(coordinator: sheetCoordinator))
            .sheet(isPresented: $showAdhkarModal) {
                adhkarSheetContent
            }
            .sheet(isPresented: $showRecitersModal) {
                recitersSheetContent
            }
            .sheet(item: $shareCardVerse) { verseKey in
                shareCardSheetContent(for: verseKey)
            }
            .sheet(item: $coveredReciter) { push in
                coveredReciterSheet(push)
            }
        let withChromeSync = withSheets
""",
        "",
    ),
    (
        "    private func withRootSettingsSync<Content: View>(\n",
        """    @ViewBuilder
    private func labRootModals<Content: View>(theme: BayaanTheme, @ViewBuilder content: () -> Content) -> some View {
        if LabFlags.on("nomodals") {
            content()
        } else if LabFlags.on("nolifecycle") {
            withRootSettingsSync(theme: theme, content: content)
        } else if LabFlags.on("nosettingssync") {
            withRootLifecycleAndSheets(content())
        } else {
            withRootLifecycleAndSheets(withRootSettingsSync(theme: theme, content: content))
        }
    }

    @ViewBuilder
    private func labMushaf<Base: View>(_ base: Base) -> some View {
        if LabFlags.on("nomushafcover") {
            base
        } else {
            withMushafPresentation(base)
        }
    }

    @ViewBuilder
    private func labSheets<Base: View>(_ base: Base) -> some View {
        if LabFlags.on("nosheets") {
            base
        } else {
            base
                .modifier(rootSheetHost(coordinator: sheetCoordinator))
                .sheet(isPresented: $showAdhkarModal) {
                    adhkarSheetContent
                }
                .sheet(isPresented: $showRecitersModal) {
                    recitersSheetContent
                }
                .sheet(item: $shareCardVerse) { verseKey in
                    shareCardSheetContent(for: verseKey)
                }
                .sheet(item: $coveredReciter) { push in
                    coveredReciterSheet(push)
                }
        }
    }

    private func withRootSettingsSync<Content: View>(
""",
    ),
)
change(
    screens + "BayaanRootView.swift",
    ("        return withRootModals(theme: activeTheme) {\n", "        LabFlags.count(\"root\", \"route \\(homeRoute != nil)\")\n        return withRootModals(theme: activeTheme) {\n"),
    ("                            tabletShell(width: proxy.size.width, theme: activeTheme)\n", "                            labTabletShell(width: proxy.size.width, theme: activeTheme)\n"),
    ("                .background(keyboardFreeSizeReader)\n", "                .background(LabFlags.on(\"nosizereader\") ? AnyView(Color.clear) : AnyView(keyboardFreeSizeReader))\n"),
)
wrap(
    screens + "BayaanRootView.swift",
    "                BayaanPlayerMorphOverlayHost(\n",
    "                // The Mushaf cover hosts its own while it is open.\n",
    "                if !LabFlags.on(\"nomorph\") {\n",
    "                }\n\n",
)
