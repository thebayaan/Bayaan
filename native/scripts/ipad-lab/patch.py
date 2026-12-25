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
        if LabFlags.off("engine") {
            LabPreviewRoot()
        } else if LabFlags.off("window"), let runtime = coordinator.runtime {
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
        "        BayaanApp.main()\n",
        "        if LabFlags.off(\"adaptor\") { LabPlainApp.main() } else { BayaanApp.main() }\n",
    ),
)
main = ios / "BayaanApp/BayaanAppMain.swift"
main.write_text(main.read_text().rstrip("\n") + """

/// The app without its delegate.
struct LabPlainApp: App {
    @State private var coordinator = BayaanAppCoordinator.shared

    var body: some Scene {
        WindowGroup {
            BayaanWindowView(coordinator: coordinator)
        }
    }
}
""")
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
)
change(
    screens + "BayaanRootView+TabContent.swift",
    (
        "    func homeStack(windowWidth: CGFloat, isTabletShell: Bool = false) -> some View {\n        RootHomeStack(route: $homeRoute, reciter: $reciterAboveHomeRoute) {\n            tabScreen(for: .home, windowWidth: windowWidth, isTabletShell: isTabletShell)\n        } page: { page in\n            switch page {\n",
        """    @ViewBuilder
    func homeStack(windowWidth: CGFloat, isTabletShell: Bool = false) -> some View {
        if LabFlags.off("rootstack") {
            LabStack()
        } else {
            labHomeStack(windowWidth: windowWidth, isTabletShell: isTabletShell)
        }
    }

    private func labHomeStack(windowWidth: CGFloat, isTabletShell: Bool) -> some View {
        RootHomeStack(route: $homeRoute, reciter: $reciterAboveHomeRoute) {
            if LabFlags.off("home") {
                Text(verbatim: "home")
            } else {
                tabScreen(for: .home, windowWidth: windowWidth, isTabletShell: isTabletShell)
            }
        } page: { page in
            if LabFlags.off("page") {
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
        """    @ViewBuilder
    private func labShell(width: CGFloat, theme: BayaanTheme) -> some View {
        if LabFlags.off("sidebar") {
            homeStack(windowWidth: width, isTabletShell: true)
        } else {
            tabletShell(width: width, theme: theme)
        }
    }

    func labTabletShell(width: CGFloat, theme: BayaanTheme) -> some View {
        labShell(width: width, theme: theme)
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
        "        withRootLifecycleAndSheets(\n            withRootSettingsSync(theme: activeTheme, content: content)\n        )\n        .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)\n",
        "        labRootModals(theme: activeTheme, content: content)\n        .modifier(LabTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language))\n",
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
        if LabFlags.off("lifecycle") {
            if LabFlags.off("settingssync") {
                content()
            } else {
                withRootSettingsSync(theme: theme, content: content)
            }
        } else if LabFlags.off("settingssync") {
            withRootLifecycleAndSheets(content())
        } else {
            withRootLifecycleAndSheets(withRootSettingsSync(theme: theme, content: content))
        }
    }

    @ViewBuilder
    private func labMushaf<Base: View>(_ base: Base) -> some View {
        if LabFlags.off("mushafcover") {
            base
        } else {
            withMushafPresentation(base)
        }
    }

    @ViewBuilder
    private func labSheets<Base: View>(_ base: Base) -> some View {
        if LabFlags.off("sheets") {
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
    (
        "                    .onChange(of: isTabletWide, initial: true) { wasTablet, isTablet in\n                        handleShellChange(wasTablet: wasTablet, isTablet: isTablet)\n                    }\n                    .accessibilityElement(children: .contain)\n                    .accessibilityIdentifier(\"bayaan_root_shell\")\n",
        "                    .modifier(LabShellChange(isTablet: isTabletWide) { wasTablet, isTablet in\n                        handleShellChange(wasTablet: wasTablet, isTablet: isTablet)\n                    })\n                    .modifier(LabContainer())\n",
    ),
    ("                        if !showFullPlayer && !showMushafModal && !showAdhkarModal && !showRecitersModal {\n", "                        if !LabFlags.off(\"notices\"), !showFullPlayer && !showMushafModal && !showAdhkarModal && !showRecitersModal {\n"),
    ("value: proxy.safeAreaInsets.top)\n", "value: LabFlags.off(\"safetop\") ? 0 : proxy.safeAreaInsets.top)\n"),
    ("                .background(keyboardFreeSizeReader)\n                .id(errorBoundaryRetryToken)\n                .allowsHitTesting(!showFullPlayer && !whatsNewController.isPresented && errorBoundary.activeErrorMessage == nil)\n                .accessibilityHidden(showFullPlayer || whatsNewController.isPresented || errorBoundary.activeErrorMessage != nil)\n",
     "                .background(LabFlags.off(\"sizereader\") ? AnyView(Color.clear) : AnyView(keyboardFreeSizeReader))\n                .modifier(LabRetryID(token: errorBoundaryRetryToken))\n                .allowsHitTesting(LabFlags.off(\"hits\") ? true : (!showFullPlayer && !whatsNewController.isPresented && errorBoundary.activeErrorMessage == nil))\n                .accessibilityHidden(LabFlags.off(\"hits\") ? false : (showFullPlayer || whatsNewController.isPresented || errorBoundary.activeErrorMessage != nil))\n                }\n"),
    ("                GeometryReader { proxy in\n                    let isTabletWide", "                if LabFlags.off(\"frame\") {\n                    labTabletShell(width: 1032, theme: activeTheme)\n                } else {\n                GeometryReader { proxy in\n                    let isTabletWide"),
    ("                if !showMushafModal {\n                    whatsNewOverlay\n", "                if !showMushafModal, !LabFlags.off(\"whatsnew\") {\n                    whatsNewOverlay\n"),
    ("            .networkStatusMonitorOverlay(networkMonitor, language: language)\n        }\n", "            .modifier(LabNetwork(monitor: networkMonitor, language: language))\n        }\n"),
)
wrap(
    screens + "BayaanRootView.swift",
    "                BayaanPlayerMorphOverlayHost(\n",
    "                // The Mushaf cover hosts its own while it is open.\n",
    "                if !LabFlags.off(\"morph\") {\n",
    "                }\n\n",
)
