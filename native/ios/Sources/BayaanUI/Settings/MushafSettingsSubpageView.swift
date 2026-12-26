import BayaanCoreModels
import SwiftUI

/// Non-owning audio backend used only by Settings -> Mushaf Settings so viewing/editing
/// Mushaf preferences never touches `AVAudioSession` or `MPRemoteCommandCenter`.
@MainActor
private final class SettingsSubpageReadOnlyAudioBackend: AudioExecutionBackend {
    func execute(effect _: AudioEffect) {}
    func configureRemoteCommands(handler _: @escaping @MainActor (PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { 0 }
}

/// Pushed / Split-View Mushaf Settings subpage (`app/(tabs)/(d.settings)/mushaf-settings.tsx`),
/// wrapping M2's full-parity `MushafSettingsSheetView(isPushed: true)` with two-way sync to
/// `AppSettingsStore`, `$themeMode`, `$script`, `$rewayah`, and 640pt iPad column cap.
public struct MushafSettingsSubpageView: View {
    @Environment(\.bayaanTheme) private var theme

    public let settingsStore: AppSettingsStore
    @Binding public var themeMode: BayaanThemeMode
    @Binding public var script: MushafScript
    @Binding public var rewayah: RewayahId
    public let hideBackButtonInSplit: Bool
    public let onOpenReadingTheme: (() -> Void)?
    public let onOpenRecitationModels: (() -> Void)?

    @State private var store: MushafReaderStore

    public init(
        engine: any BayaanEngineProtocol,
        settingsStore: AppSettingsStore,
        downloadExecutor: BayaanDownloadExecutor,
        themeMode: Binding<BayaanThemeMode>,
        script: Binding<MushafScript>,
        rewayah: Binding<RewayahId>,
        studyService: (any MushafStudyDataSource)? = nil,
        hideBackButtonInSplit: Bool = false,
        onOpenReadingTheme: (() -> Void)? = nil,
        onOpenRecitationModels: (() -> Void)? = nil
    ) {
        self.settingsStore = settingsStore
        self._themeMode = themeMode
        self._script = script
        self._rewayah = rewayah
        self.hideBackButtonInSplit = hideBackButtonInSplit
        self.onOpenReadingTheme = onOpenReadingTheme
        self.onOpenRecitationModels = onOpenRecitationModels

        let player = BayaanAudioPlayer(
            engine: engine,
            backend: SettingsSubpageReadOnlyAudioBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            downloadExecutor: downloadExecutor,
            isReadOnlyPreview: true
        )
        let readerStore = MushafReaderStore(
            engine: engine,
            player: player,
            dataSource: studyService,
            downloadExecutor: downloadExecutor,
            initialPage: settingsStore.lastReadPage,
            initialScript: settingsStore.mushafScript,
            initialRewayah: settingsStore.rewayah,
            initialThemeMode: themeMode.wrappedValue,
            initialReadingThemeId: ReadingThemeId.fromId(settingsStore.readingTheme.rawValue),
            initialTajweedEnabled: settingsStore.tajweedEnabled,
            deferInitialLoad: true,
            loadReciterCatalog: false,
            deferCatalogAndSettingsHydration: true
        )
        SavedReadingAppearance(settingsStore).apply(to: readerStore)
        if let palette = settingsStore.lastAllahNamePalette {
            readerStore.applyInitialSettingsSnapshot { $0.allahNamePalette = palette }
        }
        self._store = State(initialValue: readerStore)
    }

    private var appearanceBinding: Binding<BayaanAppearanceSegment> {
        Binding(
            get: { settingsStore.appearanceMode },
            set: { next in
                guard next == .system else {
                    settingsStore.appearanceMode = next
                    return
                }
                // Auto shows the theme saved for the device's mode; only an explicit Light/Dark
                // pairs by position. Updating the reader store here leaves the sheet nothing to pair.
                let resolved = settingsStore.setAppearanceMode(
                    .system,
                    systemIsDark: BayaanAppearanceController.shared.currentSystemIsDark()
                )
                if let mapped = ReadingThemeId.fromId(resolved.rawValue), store.readingThemeId != mapped {
                    store.readingThemeId = mapped
                }
            }
        )
    }

    public var body: some View {
        syncSizesAndRecitation(syncReadingAids(syncPageStyle(syncMushafText(syncReadingTheme(page)))))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("settings_subpage_mushaf_settings")
            .onAppear {
                // SwiftUI builds and drops this view often, so the catalogs load only once it shows.
                store.hydrateCatalogAndSettingsIfNeeded()
                Self.applySavedMushafText(from: settingsStore, to: store)
                SavedReadingAppearance(settingsStore).apply(to: store)
            }
            // The reader changes them too, while this page stays open in its tab.
            .onChange(of: SavedReadingAppearance(settingsStore)) { _, saved in
                saved.apply(to: store)
            }
    }

    @ViewBuilder
    private var page: some View {
        let title = settingsStore.translateLocalized(
            "settings:layout.mushafSettings",
            fallback: settingsStore.language == .ar ? "إعدادات المصحف" : "Mushaf Settings"
        )
        ZStack {
            theme.background.ignoresSafeArea()
            MushafSettingsSheetView(
                store: store,
                hifzController: IosRecitationController.activeShared,
                onOpenRecitationModels: onOpenRecitationModels,
                onOpenReadingTheme: onOpenReadingTheme,
                isPushed: true,
                appearanceMode: appearanceBinding
            )
            .settingsPageColumnCap()
        }
        .overlay(alignment: .top) { toast }
        .settingsSubpageChrome(
            title: title,
            language: settingsStore.language,
            hideBackButton: hideBackButtonInSplit
        )
    }

    private var toast: some View {
        ZStack {
            if let notice = store.activeToast {
                MushafToastBannerView(
                    notice: notice,
                    themeSpec: store.themeSpec,
                    onDismiss: { store.dismissToast() }
                )
                .padding(.top, 10)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.activeToast?.id)
    }

    /// Shows the rewayah and font that were last chosen anywhere, such as in the Mushaf reader while
    /// this page stayed open. The order avoids IndoPak with a rewayah it cannot draw, which the reader
    /// store would refuse or change with a message.
    @MainActor
    static func applySavedMushafText(from settingsStore: AppSettingsStore, to store: MushafReaderStore) {
        let rewayah = settingsStore.rewayah
        let renderer = MushafRenderer.from(script: settingsStore.mushafScript).effective(for: rewayah)
        if store.renderer != renderer, renderer.isCompatible(with: store.rewayah) {
            store.setRenderer(renderer)
        }
        if store.rewayah != rewayah {
            store.setRewayah(rewayah)
        }
        if store.renderer != renderer {
            store.setRenderer(renderer)
        }
    }

    /// Saves both values at once: a rewayah can change the font with it, and a half-saved pair would
    /// come back through `applySavedMushafText`.
    private func saveMushafText() {
        let nextScript = store.renderer.settingsScript
        let nextRewayah = store.rewayah
        if settingsStore.mushafScript != nextScript {
            settingsStore.mushafScript = nextScript
        }
        if settingsStore.rewayah != nextRewayah {
            settingsStore.rewayah = nextRewayah
        }
        script = nextScript
        rewayah = nextRewayah
    }

    /// Two-way sync of theme, highlighting and reading mode with `AppSettingsStore`.
    private func syncReadingTheme<Content: View>(_ content: Content) -> some View {
        content
            .onChange(of: store.readingThemeId) { _, next in
                if let mapped = BayaanReadingTheme(rawValue: next.rawValue) {
                    settingsStore.readingTheme = mapped
                    themeMode = mapped.themeMode
                }
            }
            .onChange(of: settingsStore.readingTheme) { _, next in
                if let mapped = ReadingThemeId.fromId(next.rawValue), store.readingThemeId != mapped {
                    store.readingThemeId = mapped
                }
            }
            .onChange(of: store.tajweedEnabled) { _, next in
                settingsStore.tajweedEnabled = next
            }
            .onChange(of: store.showRewayahDiffs) { _, next in
                settingsStore.rewayahDiffsEnabled = next
            }
            .onChange(of: store.readingMode) { _, next in
                if settingsStore.readingMode != next {
                    settingsStore.readingMode = next
                }
            }
    }

    private func syncMushafText<Content: View>(_ content: Content) -> some View {
        content
            .onChange(of: store.renderer) { _, _ in saveMushafText() }
            .onChange(of: store.rewayah) { _, _ in saveMushafText() }
            .onChange(of: settingsStore.mushafScript) { _, _ in
                Self.applySavedMushafText(from: settingsStore, to: store)
            }
            .onChange(of: settingsStore.rewayah) { _, _ in
                Self.applySavedMushafText(from: settingsStore, to: store)
            }
    }

    /// Two-way sync of page design, text size, weight and page themes.
    private func syncPageStyle<Content: View>(_ content: Content) -> some View {
        content
            .onChange(of: store.pageDesign) { _, next in
                if settingsStore.pageDesign != next {
                    settingsStore.pageDesign = next
                }
            }
            .onChange(of: store.fontScale) { _, next in
                if abs(settingsStore.arabicFontScale - next) > 0.005 {
                    settingsStore.arabicFontScale = next
                }
            }
            .onChange(of: store.arabicTextWeight) { _, next in
                if settingsStore.arabicTextWeight != next {
                    settingsStore.arabicTextWeight = next
                }
            }
            .onChange(of: store.showThemes) { _, next in
                if settingsStore.showThemes != next {
                    settingsStore.showThemes = next
                }
            }
    }

    /// Sync of the scroll direction, the sizes of the texts under a verse, and the recitation switches.
    private func syncSizesAndRecitation<Content: View>(_ content: Content) -> some View {
        content
            .onChange(of: store.scrollDirection) { _, next in
                if settingsStore.scrollDirection != next {
                    settingsStore.scrollDirection = next
                }
            }
            .onChange(of: store.translationFontSizeLevel) { _, next in
                if settingsStore.translationFontSizeLevel != next {
                    settingsStore.translationFontSizeLevel = next
                }
            }
            .onChange(of: store.transliterationFontSizeLevel) { _, next in
                if settingsStore.transliterationFontSizeLevel != next {
                    settingsStore.transliterationFontSizeLevel = next
                }
            }
            .onChange(of: store.recitationCheckMistakes) { _, next in
                if settingsStore.recitationCheckMistakes != next {
                    settingsStore.recitationCheckMistakes = next
                }
            }
            .onChange(of: store.recitationMistakeHaptics) { _, next in
                if settingsStore.recitationMistakeHaptics != next {
                    settingsStore.recitationMistakeHaptics = next
                }
            }
    }

    /// Sync of word by word, translation and Allah name highlighting.
    private func syncReadingAids<Content: View>(_ content: Content) -> some View {
        content
            .onChange(of: store.wbwInlineEnabled) { _, next in
                if settingsStore.wbwEnabled != next {
                    settingsStore.wbwEnabled = next
                }
            }
            .onChange(of: store.showTranslationsInVerseMode) { _, next in
                if settingsStore.readingAids.showTranslation != next {
                    settingsStore.updateReadingAids(ReadingAidsPatchModel(showTranslation: next))
                }
            }
            .onChange(of: store.showTransliterationInVerseMode) { _, next in
                if settingsStore.readingAids.showTransliteration != next {
                    settingsStore.updateReadingAids(ReadingAidsPatchModel(showTransliteration: next))
                }
            }
            .onChange(of: store.wbwShowTranslation) { _, next in
                if settingsStore.readingAids.wbwShowTranslation != next {
                    settingsStore.updateReadingAids(ReadingAidsPatchModel(wbwShowTranslation: next))
                }
            }
            .onChange(of: store.wbwShowTransliteration) { _, next in
                if settingsStore.readingAids.wbwShowTransliteration != next {
                    settingsStore.updateReadingAids(ReadingAidsPatchModel(wbwShowTransliteration: next))
                }
            }
            .onChange(of: settingsStore.language) { _, _ in
                store.reloadReadingAidsForCurrentLanguage()
            }
            .onChange(of: store.allahNameHighlightEnabled) { _, enabled in
                settingsStore.allahHighlight = enabled
                    ? (AllahHighlightStyle(rawValue: store.allahNamePalette.rawValue) ?? .gold)
                    : .none
            }
            .onChange(of: store.allahNamePalette) { _, palette in
                if store.allahNameHighlightEnabled,
                   let mapped = AllahHighlightStyle(rawValue: palette.rawValue)
                {
                    settingsStore.allahHighlight = mapped
                }
            }
    }
}
