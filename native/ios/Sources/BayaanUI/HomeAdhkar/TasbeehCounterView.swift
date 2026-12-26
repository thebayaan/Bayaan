import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Exact Tasbeeh Counter (`components/adhkar/TasbeehCounter.tsx` 1:1 — ZERO SVG Progress Arc!)

/// Concentric circular Tasbeeh Counter matching `origin/develop/components/adhkar/TasbeehCounter.tsx` 1:1:
/// - Outer circle: `ms(200)` diameter with `ms(4)` border (`#22C55E` at target, `primary @ 0.30` otherwise)
/// - Translucent overlay inside outer circle (`#22C55E @ 0.15` / `primary @ 0.10`)
/// - Inner circle: `ms(170)` diameter with numeric count (`ms(52)` Bold), `/ target` (`ms(24)`),
///   status/check badge, and percentage label — **strictly NO SVG progress arc!**
/// - Tap scale animation (`1.0 -> 0.95` 50ms -> `1.0` 100ms), Light tap haptic, Success haptic on exact
///   target hit, Medium reset haptic, and Rust `UserDb` persistence (`dhikrCountKey` scoping).
public struct TasbeehCounterView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.scenePhase) private var scenePhase
    @Environment(BayaanAnalyticsPolicyCoordinator.self) private var analytics: BayaanAnalyticsPolicyCoordinator?

    public static let successColor = Color(bayaanHex: "#22C55E")

    public let dhikrId: String
    public let targetCount: Int
    public let superCategory: AdhkarSuperCategoryModel?
    public let engine: any BayaanEngineProtocol
    @Bindable public var collectionStore: UserCollectionStore

    @State private var tapScale: CGFloat = 1.0
    @State private var localCount: Int = 0
    @State private var resolvedCountKey: String
    @State private var tapAnimationTask: Task<Void, Never>?
    @State private var debounceFlushTask: Task<Void, Never>?
    @State private var inFlightCommitTask: Task<Void, Never>?
    @State private var pendingIncrements: Int = 0
    @State private var activeCommitCount: Int = 0
    /// The day `localCount` belongs to. Pending taps were always made on this day.
    @State private var countedAt: LocalTimeContext = .now()

    public init(
        dhikrId: String,
        targetCount: Int,
        superCategory: AdhkarSuperCategoryModel? = nil,
        engine: any BayaanEngineProtocol,
        collectionStore: UserCollectionStore
    ) {
        self.dhikrId = dhikrId
        self.targetCount = max(1, targetCount)
        self.superCategory = superCategory
        self.engine = engine
        self.collectionStore = collectionStore
        self._resolvedCountKey = State(
            initialValue: AdhkarMetadataLookup.countKey(
                dhikrId: dhikrId,
                superCategory: superCategory,
                engine: engine
            )
        )
    }

    private var keyIdentity: String {
        "\(superCategory?.id ?? "")|\(dhikrId)"
    }

    private var countKey: String {
        resolvedCountKey
    }

    public var body: some View {
        let count = localCount
        let safeTarget = max(1, targetCount)
        let targetReached = count >= safeTarget
        let progress = min(1.0, Double(count) / Double(safeTarget))
        let percentage = Int((progress * 100.0).rounded())

        let outerDiameter = BayaanScale.ms(200)
        let innerDiameter = BayaanScale.ms(170)
        let borderWidth = BayaanScale.ms(4)

        VStack(spacing: 0) {
            Button(action: handleTap) {
                ZStack {
                    // Outer concentric ring (ms(200), ms(4) border — ZERO SVG progress arc)
                    Circle()
                        .fill(
                            targetReached
                                ? Self.successColor.opacity(0.10)
                                : theme.primary.opacity(0.08)
                        )
                        .overlay {
                            // Translucent progress overlay matching TasbeehCounter.tsx:109-118
                            Circle()
                                .fill(
                                    targetReached
                                        ? Self.successColor.opacity(0.15)
                                        : theme.primary.opacity(0.10)
                                )
                        }
                        .overlay {
                            Circle()
                                .strokeBorder(
                                    targetReached
                                        ? Self.successColor
                                        : theme.primary.opacity(0.30),
                                    lineWidth: borderWidth
                                )
                        }
                        .frame(width: outerDiameter, height: outerDiameter)

                    // Inner concentric circle (ms(170), 1pt border@0.20)
                    Circle()
                        .fill(theme.card)
                        .overlay {
                            Circle()
                                .strokeBorder(theme.border.opacity(0.20), lineWidth: 1)
                        }
                        .frame(width: innerDiameter, height: innerDiameter)
                        .overlay {
                            VStack(spacing: 0) {
                                HStack(alignment: .firstTextBaseline, spacing: 0) {
                                    Text(engine.formatNumber(Int64(count)))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(52), weight: .bold, language: language))
                                        .monospacedDigit()
                                        .foregroundStyle(targetReached ? Self.successColor : theme.primary)
                                    Text(" / ")
                                        .font(BayaanFont.ui(size: BayaanScale.ms(24), weight: .regular, language: language))
                                        .foregroundStyle(theme.textSecondary)
                                    Text(engine.formatNumber(Int64(safeTarget)))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(24), weight: .medium, language: language))
                                        .monospacedDigit()
                                        .foregroundStyle(theme.textSecondary)
                                }
                                // Three digits and large text sizes shrink instead of wrapping.
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                                .environment(\.layoutDirection, .leftToRight)

                                if targetReached {
                                    HStack(spacing: BayaanScale.ms(4)) {
                                        FeatherCheckCircleIconView(
                                            size: BayaanScale.ms(20),
                                            color: Self.successColor
                                        )
                                        Text(AdhkarMetadataLookup.t(engine, "player:adhkar.tasbeeh.complete", fallback: language == .ar ? "اكتمل" : "Complete"))
                                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                                            .foregroundStyle(Self.successColor)
                                    }
                                    .padding(.top, BayaanScale.ms(8))
                                } else {
                                    Text(AdhkarMetadataLookup.t(engine, "player:adhkar.tasbeeh.tapToCount", fallback: language == .ar ? "اضغط للعدّ" : "Tap to count"))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: language))
                                        .foregroundStyle(theme.textSecondary)
                                        .padding(.top, BayaanScale.ms(8))
                                }

                                Text(
                                    AdhkarMetadataLookup.tWith(
                                        engine,
                                        "player:adhkar.tasbeeh.percent",
                                        params: [TranslationParam(key: "value", value: engine.formatNumber(Int64(percentage)))],
                                        fallback: language == .ar ? "\(percentage)٪" : "\(percentage)%"
                                    )
                                )
                                    .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
                                    .monospacedDigit()
                                    .foregroundStyle(theme.textSecondary.opacity(0.70))
                                    .padding(.top, BayaanScale.ms(4))
                            }
                            .padding(.horizontal, 1)
                        }
                }
                .scaleEffect(tapScale)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                AdhkarMetadataLookup.tWith(
                    engine,
                    "player:adhkar.tasbeeh.a11yLabel",
                    params: [
                        TranslationParam(key: "current", value: engine.formatNumber(Int64(count))),
                        TranslationParam(key: "target", value: engine.formatNumber(Int64(safeTarget))),
                    ],
                    fallback: language == .ar ? "عدّاد التسبيح، \(count) من \(safeTarget)" : "Tasbeeh counter, \(count) of \(safeTarget)"
                )
            )
            .accessibilityHint(
                AdhkarMetadataLookup.t(engine, "player:adhkar.tasbeeh.a11yHint", fallback: language == .ar ? "اضغط لزيادة العدد" : "Tap to increment count")
            )
            .accessibilityIdentifier("tasbeeh_counter_tap_area")

            Button(action: handleReset) {
                HStack(spacing: BayaanScale.ms(6)) {
                    BayaanExtendedIconView(
                        .featherRefreshCw,
                        size: BayaanScale.ms(18),
                        color: theme.textSecondary
                    )
                    Text(AdhkarMetadataLookup.t(engine, "common:actions.reset", fallback: language == .ar ? "إعادة تعيين" : "Reset"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                }
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.vertical, BayaanScale.ms(10))
                .background(
                    theme.border.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
                )
                .contentShape(RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, BayaanScale.ms(20))
            .accessibilityLabel(
                AdhkarMetadataLookup.t(engine, "player:adhkar.tasbeeh.resetA11yLabel", fallback: language == .ar ? "إعادة تعيين العدّاد" : "Reset counter")
            )
            .accessibilityHint(
                AdhkarMetadataLookup.t(engine, "player:adhkar.tasbeeh.resetA11yHint", fallback: language == .ar ? "يُعيد العدد إلى الصفر" : "Resets the count to zero")
            )
            .accessibilityIdentifier("tasbeeh_counter_reset_button")
        }
        .padding(.vertical, BayaanScale.ms(20))
        .frame(maxWidth: .infinity)
        .onAppear {
            syncCountFromRust()
        }
        .onChange(of: keyIdentity) { _, _ in
            let previousKey = resolvedCountKey
            commitPendingIncrements(forKey: previousKey)
            resolvedCountKey = AdhkarMetadataLookup.countKey(
                dhikrId: dhikrId,
                superCategory: superCategory,
                engine: engine
            )
            syncCountFromRust()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                // Re-sync on foreground return for midnight rollover and external widget taps.
                syncCountFromRust()
            } else {
                commitPendingIncrements(forKey: countKey)
            }
        }
        .onChange(of: collectionStore.adhkarDailySummary) { _, _ in
            if pendingIncrements == 0 && activeCommitCount == 0 {
                localCount = Int(collectionStore.completedCount(for: countKey))
                countedAt = .now()
            }
        }
        .onDisappear {
            tapAnimationTask?.cancel()
            tapAnimationTask = nil
            tapScale = 1.0
            commitPendingIncrements(forKey: countKey)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tasbeeh_counter")
    }

    private func syncCountFromRust() {
        let now = LocalTimeContext.now()
        collectionStore.loadAdhkarDailySummary(at: now)
        if pendingIncrements == 0 && activeCommitCount == 0 {
            localCount = Int(collectionStore.completedCount(for: countKey))
            countedAt = now
        }
    }

    nonisolated static func isNewDay(_ now: LocalTimeContext, since countedAt: LocalTimeContext) -> Bool {
        now.localYmd != countedAt.localYmd
    }

    /// The reader can stay open over midnight: yesterday's taps are saved to yesterday and the count
    /// goes to today's before anything is added to it (`refreshCountsForToday`, `adhkarStore.ts:299`).
    private func startNewDayIfNeeded(now: LocalTimeContext) {
        guard Self.isNewDay(now, since: countedAt) else { return }
        commitPendingIncrements(forKey: countKey)
        collectionStore.loadAdhkarDailySummary(at: now)
        localCount = Int(collectionStore.completedCount(for: countKey))
        countedAt = now
    }

    private func animateTap() {
        tapAnimationTask?.cancel()
        withAnimation(.easeOut(duration: 0.05)) {
            tapScale = 0.95
        }
        tapAnimationTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(55))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.10)) {
                tapScale = 1.0
            }
        }
    }

    private func handleTap() {
        animateTap()
        startNewDayIfNeeded(now: .now())
        let nextCount = localCount + 1
        localCount = nextCount
        pendingIncrements += 1
        scheduleDebouncedFlush()

        #if os(iOS)
        BayaanHaptics.impact(.light)
        if nextCount == targetCount {
            BayaanHaptics.success()
        }
        #endif
        if nextCount == targetCount {
            analytics?.captureAdhkar(.tasbeehCompleted(dhikrId: dhikrId, targetCount: targetCount))
        }
    }

    private func scheduleDebouncedFlush() {
        debounceFlushTask?.cancel()
        let key = countKey
        debounceFlushTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            commitPendingIncrements(forKey: key)
        }
    }

    private func commitPendingIncrements(forKey key: String) {
        debounceFlushTask?.cancel()
        debounceFlushTask = nil
        guard pendingIncrements > 0 else { return }
        let countToCommit = pendingIncrements
        pendingIncrements = 0
        activeCommitCount += 1

        let previousTask = inFlightCommitTask
        let eng = engine
        let safeTarget = UInt32(max(1, targetCount))
        let tappedAt = countedAt
        let store = collectionStore

        inFlightCommitTask = Task { @MainActor in
            await previousTask?.value
            let lastCount: Int? = await Task.detached(priority: .userInitiated) {
                var latest: Int?
                for _ in 0..<countToCommit {
                    if let updated = try? eng.incrementAdhkarProgress(
                        dhikrKey: key,
                        time: tappedAt,
                        targetCount: safeTarget,
                        wrapAtTarget: false
                    ) {
                        latest = Int(updated.count)
                    }
                }
                return latest
            }.value

            activeCommitCount = max(0, activeCommitCount - 1)
            let now = LocalTimeContext.now()
            store.loadAdhkarDailySummary(at: now)
            if key == countKey && pendingIncrements == 0 && activeCommitCount == 0 {
                if let lastCount, !Self.isNewDay(now, since: tappedAt) {
                    localCount = lastCount
                } else {
                    localCount = Int(store.completedCount(for: key))
                }
                countedAt = now
            }
        }
    }

    private func handleReset() {
        let now = LocalTimeContext.now()
        startNewDayIfNeeded(now: now)
        debounceFlushTask?.cancel()
        debounceFlushTask = nil
        pendingIncrements = 0
        localCount = 0
        activeCommitCount += 1

        let previousTask = inFlightCommitTask
        let eng = engine
        let key = countKey
        let store = collectionStore

        inFlightCommitTask = Task { @MainActor in
            await previousTask?.value
            await Task.detached(priority: .userInitiated) {
                try? eng.resetAdhkarProgress(dhikrKey: key, time: now)
            }.value
            activeCommitCount = max(0, activeCommitCount - 1)
            store.loadAdhkarDailySummary(at: LocalTimeContext.now())
            if key == countKey && pendingIncrements == 0 && activeCommitCount == 0 {
                localCount = Int(store.completedCount(for: key))
            }
        }

        #if os(iOS)
        BayaanHaptics.impact(.medium)
        #endif
    }
}

/// Exact open-top Feather `check-circle` icon (`viewBox="0 0 24 24"`, `strokeWidth=2`, round cap/join)
/// matching `origin/develop/components/adhkar/TasbeehCounter.tsx:134-138`.
private struct FeatherCheckCircleIconView: View {
    let size: CGFloat
    let color: Color

    private static let arcPath = SVGPathParser.parse("M22 11.08 V12 a10 10 0 1 1 -5.93 -9.14")
    private static let checkPath = SVGPathParser.parse("M22 4 L12 14.01 L9 11.01")

    var body: some View {
        let strokeWidth = max(1.0, 2.0 * (size / 24.0))
        ZStack {
            BayaanIconLayerShape(normalizedPath: Self.arcPath)
                .stroke(color, style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round))
            BayaanIconLayerShape(normalizedPath: Self.checkPath)
                .stroke(color, style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
