import BayaanCoreModels
import SwiftUI

/// Exact 1:1 SwiftUI port of `origin/develop/app/(tabs)/(d.settings)/storage.tsx`:
/// - 5-segment horizontal stacked storage bar (`height: ms(8)`, `radius: ms(4)`) driven 100% by
///   Rust `engine.storageUsageSummaryForDevice` (`MIN_PERCENTAGE = 2%` widening + proportional scaling)
/// - Exact 5 ordered categories & hex colors from Rust `engine.storageCategories()`:
///   `Other apps` (`#007AFF`), `Downloads` (`#34C759`), `Uploads` (`#FF9500`), `Cache` (`#8E8E93`), `Free` (`#E5E5EA`)
/// - Rust-formatted localized byte sizes (`engine.formatStorageBytes`)
/// - Mutually locked (`isClearing`) destructive actions with `confirmDestructive`:
///   1. Remove all downloads (`collectionStore.deleteAllDownloads()` + `downloadExecutor.runOrphanSweepAsync()`)
///   2. Clear cache (strict order: stop/reset player + delete Rust `storageClearPlayerCacheKeys()` ->
///      Rust `clearCacheDirectoryResilient` preserving all 6 `PROTECTED_CACHE_ENTRIES` -> refresh)
///   3. Clear recognition models (shown when on-device Tilawa models occupy storage, cleanly deleting
///      both `recitation` and legacy `tilawa-models` directories!)
public struct StorageSettingsView: View {
    @Environment(\.bayaanTheme) private var theme

    @Bindable public var settingsStore: AppSettingsStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    @Bindable public var collectionStore: UserCollectionStore
    public let player: BayaanAudioPlayer?
    public let hideBackButtonInSplit: Bool

    @State private var summary: StorageUsageSummaryModel?
    @State private var isLoading: Bool = true
    @State private var loadError: String?
    @State private var isClearing: Bool = false

    @State private var confirmRemoveDownloads: Bool = false
    @State private var confirmClearCache: Bool = false
    @State private var confirmClearModels: Bool = false

    @State private var alertTitle: String = ""
    @State private var alertMessage: String = ""
    @State private var showAlert: Bool = false

    public init(
        settingsStore: AppSettingsStore,
        downloadExecutor: BayaanDownloadExecutor,
        collectionStore: UserCollectionStore,
        player: BayaanAudioPlayer? = nil,
        hideBackButtonInSplit: Bool = false
    ) {
        self.settingsStore = settingsStore
        self.downloadExecutor = downloadExecutor
        self.collectionStore = collectionStore
        self.player = player
        self.hideBackButtonInSplit = hideBackButtonInSplit
    }

    private struct ResolvedSegment: Identifiable {
        let id: StorageCategoryIdKind
        let label: String
        let bytes: UInt64
        let color: Color
        let percentage: Double
    }

    private var computedSegments: [ResolvedSegment] {
        let specs = settingsStore.engine.storageCategories()
        let specById = Dictionary(uniqueKeysWithValues: specs.map { ($0.id, $0) })
        let usage = summary?.usage ?? StorageUsageBreakdownInputModel(
            downloadsBytes: 0,
            uploadsBytes: 0,
            cacheBytes: 0,
            deviceTotalBytes: 0,
            deviceFreeBytes: 0,
            otherAppsBytes: 0
        )
        let segs = summary?.segments ?? StorageBarSegmentsModel()
        let orderedIds: [StorageCategoryIdKind] = [.otherApps, .downloads, .uploads, .cache, .free]

        let isArabic = settingsStore.language == .ar
        return orderedIds.map { catId in
            let spec = specById[catId]
            let colorHex: String
            let bytes: UInt64
            let pct: Double
            let fallbackLabel: String
            switch catId {
            case .otherApps:
                colorHex = spec?.colorHex ?? "#007AFF"
                bytes = usage.otherAppsBytes
                pct = segs.otherAppsPct
                fallbackLabel = isArabic ? "تطبيقات أخرى" : "Other apps"
            case .downloads:
                colorHex = spec?.colorHex ?? "#34C759"
                bytes = usage.downloadsBytes
                pct = segs.downloadsPct
                fallbackLabel = isArabic ? "التنزيلات" : "Downloads"
            case .uploads:
                colorHex = spec?.colorHex ?? "#FF9500"
                bytes = usage.uploadsBytes
                pct = segs.uploadsPct
                fallbackLabel = isArabic ? "الملفات المستوردة" : "Uploads"
            case .cache:
                colorHex = spec?.colorHex ?? "#8E8E93"
                bytes = usage.cacheBytes
                pct = segs.cachePct
                fallbackLabel = isArabic ? "ذاكرة التخزين المؤقت" : "Cache"
            case .free:
                colorHex = spec?.colorHex ?? "#E5E5EA"
                bytes = usage.deviceFreeBytes
                pct = segs.freePct
                fallbackLabel = isArabic ? "متاح" : "Free"
            }
            let label = spec.map {
                settingsStore.translateLocalized($0.labelI18nKey, fallback: fallbackLabel)
            } ?? fallbackLabel
            return ResolvedSegment(
                id: catId,
                label: label,
                bytes: bytes,
                color: Color(bayaanHex: colorHex),
                percentage: pct
            )
        }
    }

    private var tilawaModelsBytes: UInt64 {
        summary?.disk.tilawaModelsBytes ?? 0
    }

    private var formattedTilawaModelsMb: String {
        let mb = Double(tilawaModelsBytes) / (1024.0 * 1024.0)
        return settingsStore.engine.formatDecimal(
            language: settingsStore.language,
            value: mb,
            decimals: 1
        )
    }

    public var body: some View {
        let isArabic = settingsStore.language == .ar
        let title = settingsStore.translateLocalized(
            "settings:layout.storage",
            fallback: isArabic ? "التخزين" : "Storage"
        )

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                if isLoading {
                    VStack {
                        Text(settingsStore.translateLocalized(
                            "settings:storage.loading",
                            fallback: isArabic ? "جارٍ تحميل معلومات التخزين…" : "Loading storage information..."
                        ))
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: settingsStore.language))
                        .foregroundStyle(theme.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, BayaanScale.ms(60))
                } else if let loadError {
                    VStack(spacing: BayaanScale.ms(16)) {
                        SettingsVectorIconView(
                            .featherAlertCircle,
                            size: BayaanScale.ms(48),
                            color: theme.error
                        )
                        Text(loadError)
                            .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: settingsStore.language))
                            .foregroundStyle(theme.text.opacity(0.85))
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, BayaanScale.ms(60))
                } else {
                    let segments = computedSegments

                    // Storage Breakdown Header
                    let breakdownTitle = settingsStore.translateLocalized(
                        "settings:storage.breakdownHeader",
                        fallback: isArabic ? "توزيع مساحة التخزين" : "Storage Breakdown"
                    )
                    SettingsPhoneSectionHeader(
                        breakdownTitle,
                        language: settingsStore.language,
                        tracking: settingsStore.latinTracking(1.2),
                        useTertiaryColor: true,
                        bottomPadding: BayaanScale.ms(10)
                    )

                    // Exact 5-Segment Horizontal Stacked Bar (`height: ms(8)`, `radius: ms(4)`)
                    GeometryReader { proxy in
                        HStack(spacing: 0) {
                            ForEach(segments) { segment in
                                let width = max(0, proxy.size.width * (segment.percentage / 100.0))
                                if width > 0 {
                                    Rectangle()
                                        .fill(segment.color)
                                        .frame(width: width, height: BayaanScale.ms(8))
                                }
                            }
                        }
                        .frame(width: proxy.size.width, height: BayaanScale.ms(8), alignment: .leading)
                    }
                    .frame(height: BayaanScale.ms(8))
                    .background(theme.text.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(4), style: .continuous))
                    .padding(.bottom, BayaanScale.ms(24))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(breakdownTitle)
                    .accessibilityIdentifier("storage_stacked_bar")

                    // 5-Category Legend
                    VStack(spacing: BayaanScale.ms(16)) {
                        ForEach(segments) { segment in
                            HStack(spacing: BayaanScale.ms(12)) {
                                Circle()
                                    .fill(segment.color)
                                    .frame(width: BayaanScale.ms(10), height: BayaanScale.ms(10))

                                Text(segment.label)
                                    .font(BayaanFont.ui(
                                        size: BayaanScale.ms(13.5),
                                        weight: .regular,
                                        language: settingsStore.language
                                    ))
                                    .foregroundStyle(theme.text.opacity(0.85))
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Text(settingsStore.formatStorageBytes(segment.bytes))
                                    .font(BayaanFont.ui(
                                        size: BayaanScale.ms(13.5),
                                        weight: .medium,
                                        language: settingsStore.language
                                    ))
                                    .foregroundStyle(theme.text.opacity(0.85))
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("storage_category_\(segment.id.rawValue)")
                        }
                    }
                    .padding(.bottom, BayaanScale.ms(32))

                    // Manage Storage Header
                    SettingsPhoneSectionHeader(
                        settingsStore.translateLocalized(
                            "settings:storage.manageHeader",
                            fallback: isArabic ? "إدارة التخزين" : "Manage Storage"
                        ),
                        language: settingsStore.language,
                        tracking: settingsStore.latinTracking(1.2),
                        useTertiaryColor: true,
                        bottomPadding: BayaanScale.ms(10)
                    )

                    VStack(spacing: BayaanScale.ms(12)) {
                        actionCard(
                            title: settingsStore.translateLocalized(
                                "settings:storage.removeDownloadsTitle",
                                fallback: isArabic ? "إزالة جميع التنزيلات" : "Remove all downloads"
                            ),
                            description: settingsStore.translateLocalized(
                                "settings:storage.removeDownloadsDescription",
                                fallback: isArabic
                                    ? "إزالة كل محتوى القرآن الذي نزّلته للاستخدام دون اتصال."
                                    : "Remove all the Quran content you have downloaded for offline use."
                            ),
                            buttonLabel: settingsStore.translateLocalized(
                                "common:actions.remove",
                                fallback: isArabic ? "إزالة" : "Remove"
                            ),
                            identifier: "storage_remove_downloads_button"
                        ) {
                            guard !isClearing else { return }
                            confirmRemoveDownloads = true
                        }

                        actionCard(
                            title: settingsStore.translateLocalized(
                                "settings:storage.clearCacheTitle",
                                fallback: isArabic ? "مسح ذاكرة التخزين المؤقت" : "Clear cache"
                            ),
                            description: settingsStore.translateLocalized(
                                "settings:storage.clearCacheDescription",
                                fallback: isArabic
                                    ? "وفّر مساحة بمسح الملفات المؤقتة. سيُعاد أيضًا ضبط المشغّل وقسم «متابعة الاستماع». لن تُزال تنزيلاتك."
                                    : "Free up storage by clearing temporary files. This also resets the player and Continue Listening. Your downloads won't be removed."
                            ),
                            buttonLabel: settingsStore.translateLocalized(
                                "common:actions.clear",
                                fallback: isArabic ? "مسح" : "Clear"
                            ),
                            identifier: "storage_clear_cache_button"
                        ) {
                            guard !isClearing else { return }
                            confirmClearCache = true
                        }

                        if tilawaModelsBytes > 0 {
                            let sizeMb = formattedTilawaModelsMb
                            actionCard(
                                title: settingsStore.translateLocalized(
                                    "settings:mushafSettings.recitation.removeModel",
                                    fallback: isArabic ? "إزالة نموذج التعرّف" : "Remove recognition model"
                                ),
                                description: settingsStore.translateWithLocalized(
                                    "settings:mushafSettings.recitation.removeMessage",
                                    params: [TranslationParam(key: "size", value: sizeMb)],
                                    fallback: isArabic
                                        ? "يحرّر \(sizeMb) ميغابايت. يُنزَّل من جديد في المرة القادمة التي تضغط فيها على الميكروفون."
                                        : "Frees \(sizeMb) MB. It downloads again the next time you tap the mic."
                                ),
                                buttonLabel: settingsStore.translateLocalized(
                                    "common:actions.remove",
                                    fallback: isArabic ? "إزالة" : "Remove"
                                ),
                                identifier: "storage_clear_models_button"
                            ) {
                                guard !isClearing else { return }
                                confirmClearModels = true
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, BayaanScale.ms(24))
            .padding(.vertical, BayaanScale.ms(20))
            .padding(.bottom, BayaanScale.ms(160))
            .settingsPageColumnCap()
        }
        .background(theme.background.ignoresSafeArea())
        .settingsSubpageChrome(
            title: title,
            language: settingsStore.language,
            hideBackButton: hideBackButtonInSplit
        )
        .task {
            await refreshStorage()
        }
        .settingsConfirmDestructive(
            isPresented: $confirmRemoveDownloads,
            title: settingsStore.translateLocalized(
                "settings:storage.removeDownloadsTitle",
                fallback: isArabic ? "إزالة جميع التنزيلات" : "Remove all downloads"
            ),
            message: settingsStore.translateLocalized(
                "settings:storage.removeDownloadsConfirm",
                fallback: isArabic
                    ? "هل تريد بالتأكيد إزالة كل المحتوى الذي نزّلته؟ لا يمكن التراجع عن هذا الإجراء."
                    : "Are you sure you want to remove all downloaded content? This action cannot be undone."
            ),
            confirmLabel: settingsStore.translateLocalized(
                "common:actions.remove",
                fallback: isArabic ? "إزالة" : "Remove"
            ),
            cancelLabel: settingsStore.translateLocalized(
                "common:actions.cancel",
                fallback: isArabic ? "إلغاء" : "Cancel"
            ),
            onConfirm: {
                Task { await executeRemoveAllDownloads() }
            }
        )
        .settingsConfirmDestructive(
            isPresented: $confirmClearCache,
            title: settingsStore.translateLocalized(
                "settings:storage.clearCacheTitle",
                fallback: isArabic ? "مسح ذاكرة التخزين المؤقت" : "Clear cache"
            ),
            message: settingsStore.translateLocalized(
                "settings:storage.clearCacheConfirm",
                fallback: isArabic
                    ? "سيؤدي هذا إلى مسح الملفات المؤقتة وإعادة ضبط المشغّل: سيتوقف التشغيل، وستُمسح قائمة الانتظار وقسم «متابعة الاستماع» وإعدادات التشغيل (السرعة والتكرار ومؤقت النوم). لن تُزال تنزيلاتك."
                    : "This clears temporary files and resets the player: playback stops, and your queue, Continue Listening and playback settings (speed, repeat, sleep timer) are cleared. Your downloads won't be removed."
            ),
            confirmLabel: settingsStore.translateLocalized(
                "common:actions.clear",
                fallback: isArabic ? "مسح" : "Clear"
            ),
            cancelLabel: settingsStore.translateLocalized(
                "common:actions.cancel",
                fallback: isArabic ? "إلغاء" : "Cancel"
            ),
            onConfirm: {
                Task { await executeClearCache() }
            }
        )
        .settingsConfirmDestructive(
            isPresented: $confirmClearModels,
            title: settingsStore.translateLocalized(
                "settings:mushafSettings.recitation.removeTitle",
                fallback: isArabic ? "إزالة نموذج التعرّف؟" : "Remove recognition model?"
            ),
            message: settingsStore.translateWithLocalized(
                "settings:mushafSettings.recitation.removeMessage",
                params: [TranslationParam(
                    key: "size",
                    value: formattedTilawaModelsMb
                )],
                fallback: isArabic
                    ? "يحرّر \(formattedTilawaModelsMb) ميغابايت. يُنزَّل من جديد في المرة القادمة التي تضغط فيها على الميكروفون."
                    : "Frees \(formattedTilawaModelsMb) MB. It downloads again the next time you tap the mic."
            ),
            confirmLabel: settingsStore.translateLocalized(
                "common:actions.remove",
                fallback: isArabic ? "إزالة" : "Remove"
            ),
            cancelLabel: settingsStore.translateLocalized(
                "common:actions.cancel",
                fallback: isArabic ? "إلغاء" : "Cancel"
            ),
            onConfirm: {
                Task { await executeClearModels() }
            }
        )
        .alert(alertTitle, isPresented: $showAlert) {
            Button(
                settingsStore.translateLocalized(
                    "common:actions.ok",
                    fallback: isArabic ? "حسنًا" : "OK"
                ),
                role: .cancel
            ) {}
        } message: {
            Text(alertMessage)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings_subpage_storage")
    }

    private func actionCard(
        title: String,
        description: String,
        buttonLabel: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        let cardShape = RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
        let btnShape = RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)

        return HStack(spacing: BayaanScale.ms(16)) {
            VStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
                Text(title)
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(13.5),
                        weight: .semibold,
                        language: settingsStore.language
                    ))
                    .foregroundStyle(theme.text.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(description)
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(11.5),
                        weight: .regular,
                        language: settingsStore.language
                    ))
                    .lineSpacing(BayaanLineHeight.spacing(
                        targetLineHeight: BayaanScale.ms(17),
                        fontSize: BayaanScale.ms(11.5),
                        weight: .regular,
                        language: settingsStore.language
                    ))
                    .padding(.vertical, BayaanLineHeight.verticalPad(
                        targetLineHeight: BayaanScale.ms(17),
                        fontSize: BayaanScale.ms(11.5),
                        weight: .regular,
                        language: settingsStore.language
                    ))
                    .foregroundStyle(theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                guard !isClearing else { return }
                action()
            } label: {
                Text(buttonLabel)
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(14),
                        weight: .semibold,
                        language: settingsStore.language
                    ))
                    .foregroundStyle(theme.background)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, BayaanScale.ms(20))
                    .padding(.vertical, BayaanScale.ms(10))
                    .background(theme.text.opacity(isClearing ? 0.4 : 1.0), in: btnShape)
            }
            .buttonStyle(.plain)
            .disabled(isClearing)
            .allowsHitTesting(!isClearing)
            .accessibilityLabel(buttonLabel)
            .accessibilityIdentifier(identifier)
        }
        .padding(BayaanScale.ms(16) + 1)
        .background(theme.text.opacity(0.04), in: cardShape)
        .overlay(cardShape.strokeBorder(theme.text.opacity(0.06), lineWidth: 1))
    }

    // MARK: - Rust-Driven Storage Loading & Safe Cleanup Operations

    private func refreshStorage() async {
        let engine = settingsStore.engine
        let docsPath = downloadExecutor.documentsDirectory.path
        let cachesPath = downloadExecutor.cachesDirectory.path
        let loaded = await Task.detached(priority: .utility) {
            let (total, free) = Self.readDeviceDiskStats()
            let paths = StoragePathsModel(
                documentsDir: docsPath,
                cachesDir: cachesPath
            )
            return engine.storageUsageSummaryForDevice(
                paths: paths,
                deviceTotalBytes: total,
                deviceFreeBytes: free
            )
        }.value
        summary = loaded
        loadError = nil
        isLoading = false
    }

    private func executeRemoveAllDownloads() async {
        guard !isClearing else { return }
        isClearing = true
        defer { isClearing = false }
        do {
            _ = collectionStore.deleteAllDownloads()
            _ = try await downloadExecutor.runOrphanSweepAsync()
            await refreshStorage()
            let isArabic = settingsStore.language == .ar
            presentAlert(
                title: settingsStore.translateLocalized(
                    "settings:storage.success",
                    fallback: isArabic ? "تم بنجاح" : "Success"
                ),
                message: settingsStore.translateLocalized(
                    "settings:storage.removeDownloadsSuccess",
                    fallback: isArabic ? "تمت إزالة جميع التنزيلات." : "All downloads have been removed."
                )
            )
        } catch {
            let isArabic = settingsStore.language == .ar
            presentAlert(
                title: settingsStore.translateLocalized(
                    "settings:storage.error",
                    fallback: isArabic ? "خطأ" : "Error"
                ),
                message: settingsStore.translateLocalized(
                    "settings:storage.removeDownloadsError",
                    fallback: isArabic ? "تعذّرت إزالة التنزيلات." : "Failed to remove downloads."
                )
            )
        }
    }

    /// Exact mandatory Clear Cache sequence (`storage.tsx:126-151`):
    /// 1. Stop & clear player state + remove Rust `storageClearPlayerCacheKeys()` first
    /// 2. Call Rust `clearCacheDirectoryResilient` (preserving all 6 `PROTECTED_CACHE_ENTRIES` + `bayaan_data/`)
    /// 3. Refresh storage breakdown and show confirmation alert.
    private func executeClearCache() async {
        guard !isClearing else { return }
        isClearing = true
        defer { isClearing = false }

        // Step 1: Stop player & clear ALL player cache/session/position/rate/repeat/sleep-timer state
        // before emptying the caches folder so nothing restores after Clear Cache.
        let engine = settingsStore.engine
        if let player {
            player.resetPlayerCacheState()
        } else {
            UserDefaults.standard.removeObject(forKey: BayaanAudioPlayer.sessionPersistenceKey)
            _ = try? engine.deletePreference(key: BayaanAudioPlayer.sessionPersistenceKey)
            _ = try? engine.deletePreference(key: BayaanAudioPlayer.repeatModePrefKey)
            _ = try? engine.deletePreference(key: BayaanAudioPlayer.sleepTimerPrefKey)
            _ = try? engine.updateAppSettings(AppSettingsPatchModel(playbackSpeed: 1.0))
        }
        for key in engine.storageClearPlayerCacheKeys() {
            _ = try? engine.deletePreference(key: key)
        }
        _ = try? engine.clearListeningHistory()

        // Step 2: Resilient Rust cache directory wipe honoring all 6 protected exclusions
        let cachesPath = downloadExecutor.cachesDirectory.path
        let report = await Task.detached(priority: .utility) {
            engine.clearCacheDirectoryResilient(cachesDir: cachesPath, bundledAssetsDir: nil)
        }.value

        // Step 3: Refresh breakdown
        await refreshStorage()

        let isArabic = settingsStore.language == .ar
        if !report.errors.isEmpty && report.deletedEntries == 0 {
            presentAlert(
                title: settingsStore.translateLocalized(
                    "settings:storage.error",
                    fallback: isArabic ? "خطأ" : "Error"
                ),
                message: settingsStore.translateLocalized(
                    "settings:storage.clearCacheError",
                    fallback: isArabic ? "تعذّر مسح ذاكرة التخزين المؤقت." : "Failed to clear cache."
                )
            )
        } else {
            presentAlert(
                title: settingsStore.translateLocalized(
                    "settings:storage.success",
                    fallback: isArabic ? "تم بنجاح" : "Success"
                ),
                message: settingsStore.translateLocalized(
                    "settings:storage.clearCacheSuccess",
                    fallback: isArabic ? "تم مسح ذاكرة التخزين المؤقت." : "Cache has been cleared."
                )
            )
        }
    }

    private func executeClearModels() async {
        guard !isClearing else { return }
        isClearing = true
        defer { isClearing = false }

        let docsPath = downloadExecutor.documentsDirectory.path
        let engine = settingsStore.engine
        let plan = engine.downloadPlanTilawaV1Bundle(docsDir: docsPath, includeSecondLook: true)
        let v5PlanFull = engine.downloadPlanTilawaV5Bundle(docsDir: docsPath, fullTier: true)
        let v5PlanLite = engine.downloadPlanTilawaV5Bundle(docsDir: docsPath, fullTier: false)
        let allSpecs = plan.specs + v5PlanFull.specs + v5PlanLite.specs
        let activeSubdir = summary?.tilawaModelsSubdir ?? "recitation"
        let legacySubdir = summary?.legacyTilawaModelsSubdir ?? "tilawa-models"
        await Task.detached(priority: .utility) {
            let fm = FileManager.default
            for spec in allSpecs {
                try? fm.removeItem(atPath: spec.finalPath)
                try? fm.removeItem(atPath: spec.partPath)
            }
            for subdir in [activeSubdir, legacySubdir] where !subdir.isEmpty {
                let dir = URL(fileURLWithPath: docsPath).appendingPathComponent(subdir)
                if fm.fileExists(atPath: dir.path) {
                    try? fm.removeItem(at: dir)
                }
            }
        }.value

        await refreshStorage()
        let isArabic = settingsStore.language == .ar
        presentAlert(
            title: settingsStore.translateLocalized(
                "settings:storage.success",
                fallback: isArabic ? "تم بنجاح" : "Success"
            ),
            message: isArabic
                ? "تمت إزالة نموذج التعرّف على التلاوة."
                : "Recognition models have been removed."
        )
    }

    nonisolated private static func readDeviceDiskStats() -> (total: UInt64, free: UInt64) {
        let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
        let total = (attrs?[.systemSize] as? NSNumber)?.uint64Value ?? 0
        let free = (attrs?[.systemFreeSize] as? NSNumber)?.uint64Value ?? 0
        return (total, free)
    }

    private func presentAlert(title: String, message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }
}
