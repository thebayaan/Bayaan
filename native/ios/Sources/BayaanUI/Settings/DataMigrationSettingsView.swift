import BayaanCoreModels
import SwiftUI

/// Imports the data of the old app later, after "Open Bayaan without the old data"
/// (`MigrationPage.kt` on Android). Settings lists it only while there is such an import.
public struct DataMigrationSettingsView: View {
    @Environment(\.bayaanTheme) private var theme
    /// The app's own coordinator, which receives the progress. It also outlives this page.
    @Environment(RnUpgradeCoordinator.self) private var appCoordinator: RnUpgradeCoordinator?

    @Bindable public var settingsStore: AppSettingsStore
    public let collectionStore: UserCollectionStore
    public let downloadExecutor: BayaanDownloadExecutor
    public let hideBackButtonInSplit: Bool

    @State private var ownCoordinator = RnUpgradeCoordinator()

    public init(
        settingsStore: AppSettingsStore,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        hideBackButtonInSplit: Bool = false
    ) {
        self.settingsStore = settingsStore
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.hideBackButtonInSplit = hideBackButtonInSplit
    }

    private var coordinator: RnUpgradeCoordinator { appCoordinator ?? ownCoordinator }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            SettingsCardSurface(cornerRadius: BayaanScale.ms(14)) {
                VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
                    status
                    if !coordinator.state.isCompleted {
                        importButton
                    }
                }
                .padding(BayaanScale.ms(16))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.vertical, BayaanScale.ms(16))
        }
        .background(theme.background.ignoresSafeArea())
        .settingsSubpageChrome(
            title: DataMigrationText.title(settingsStore),
            language: settingsStore.language,
            hideBackButton: hideBackButtonInSplit
        )
        .accessibilityIdentifier("settings_subpage_data_migration")
    }

    @ViewBuilder
    private var status: some View {
        if coordinator.state.isMigrating {
            ProgressView(value: coordinator.state.progressFraction, total: 1)
                .progressViewStyle(.linear)
                .tint(theme.text)
            line(DataMigrationText.running(settingsStore), color: theme.text)
        } else if coordinator.state.isCompleted {
            line(DataMigrationText.done(settingsStore), color: theme.text)
                .accessibilityIdentifier("data_migration_done")
        } else {
            line(DataMigrationText.explanation(settingsStore), color: theme.text)
            if let error = coordinator.laterImportError {
                line(error.userMessage(engine: settingsStore.engine), color: theme.textSecondary)
                    .accessibilityIdentifier("data_migration_error")
            }
        }
    }

    private func line(_ text: String, color: Color) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .regular, language: settingsStore.language))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var importButton: some View {
        Button {
            let settingsStore = settingsStore
            let collectionStore = collectionStore
            let downloadExecutor = downloadExecutor
            coordinator.importLater(engine: settingsStore.engine) {
                settingsStore.refreshFromEngine()
                AdhkarLayoutSettingsStore.shared.resetAndRehydrate(
                    engine: settingsStore.engine,
                    language: settingsStore.language
                )
                collectionStore.refreshFromEngine()
                downloadExecutor.forgetDownloadRecords()
            }
        } label: {
            Text(DataMigrationText.button(settingsStore))
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: settingsStore.language))
                .foregroundStyle(theme.background)
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.ms(12))
                .background(theme.text, in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(coordinator.state.isMigrating)
        .opacity(coordinator.state.isMigrating ? 0.5 : 1)
        .accessibilityIdentifier("data_migration_run_button")
    }
}

@MainActor
enum DataMigrationText {
    private static func text(_ store: AppSettingsStore, _ key: String, _ en: String, _ ar: String) -> String {
        store.translateLocalized(key, fallback: store.language == .ar ? ar : en)
    }

    static func title(_ store: AppSettingsStore) -> String {
        text(store, "native:upgrade.pageTitle", "Data Migration", "نقل البيانات")
    }

    static func explanation(_ store: AppSettingsStore) -> String {
        text(
            store,
            "native:upgrade.pageExplanation",
            "Bookmarks, notes, highlights, playlists, listening history and settings of the old app can still be imported. The original data stays as it is.",
            "ما زال بالإمكان استيراد العلامات المرجعية والملاحظات والتظليلات وقوائم التشغيل وسجل الاستماع والإعدادات من التطبيق السابق. تبقى البيانات الأصلية كما هي."
        )
    }

    static func running(_ store: AppSettingsStore) -> String {
        text(store, "native:upgrade.running", "Importing your data…", "جارٍ استيراد بياناتك…")
    }

    static func done(_ store: AppSettingsStore) -> String {
        text(store, "native:upgrade.done", "Your previous data has been imported.", "تم استيراد بياناتك السابقة.")
    }

    static func button(_ store: AppSettingsStore) -> String {
        text(store, "native:upgrade.importNow", "Import now", "استيراد الآن")
    }
}
