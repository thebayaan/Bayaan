import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Home Card Action Localization (`locales/*/sheets.json` `homeCardOptions.*`)

internal enum HomeCardActionLocalization {
    static func label(
        for action: HomeCardActionModel,
        input: HomeCardOptionsInputModel,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        switch action.id {
        case .continue:
            return BayaanLocalizedText.t(
                engine,
                "sheets:homeCardOptions.continuePlaying",
                language: language,
                en: "Continue playing",
                ar: "متابعة التشغيل"
            )
        case .queue:
            return BayaanLocalizedText.t(
                engine,
                "sheets:homeCardOptions.addToQueue",
                language: language,
                en: "Add to queue",
                ar: "إضافة إلى قائمة الانتظار"
            )
        case .reciter:
            return BayaanLocalizedText.t(
                engine,
                "sheets:homeCardOptions.goToReciter",
                language: language,
                en: "Go to reciter",
                ar: "الانتقال إلى القارئ"
            )
        case .favorite:
            return input.isFavoriteReciter
                ? BayaanLocalizedText.t(
                    engine,
                    "sheets:homeCardOptions.removeReciterFromFavorites",
                    language: language,
                    en: "Remove reciter from favorites",
                    ar: "إزالة القارئ من المفضلة"
                )
                : BayaanLocalizedText.t(
                    engine,
                    "sheets:homeCardOptions.addReciterToFavorites",
                    language: language,
                    en: "Add reciter to favorites",
                    ar: "إضافة القارئ إلى المفضلة"
                )
        case .love:
            return input.isLoved
                ? BayaanLocalizedText.t(
                    engine,
                    "sheets:homeCardOptions.removeFromLoved",
                    language: language,
                    en: "Remove from loved",
                    ar: "إزالة من المحبّبة"
                )
                : BayaanLocalizedText.t(
                    engine,
                    "sheets:homeCardOptions.addToLoved",
                    language: language,
                    en: "Add to loved",
                    ar: "إضافة إلى المحبّبة"
                )
        case .collection:
            return BayaanLocalizedText.t(
                engine,
                "sheets:homeCardOptions.addToCollection",
                language: language,
                en: "Add to collection",
                ar: "إضافة إلى مكتبتي"
            )
        case .share:
            return BayaanLocalizedText.t(
                engine,
                "common:actions.share",
                language: language,
                en: "Share",
                ar: "مشاركة"
            )
        case .remove:
            return BayaanLocalizedText.t(
                engine,
                "sheets:homeCardOptions.removeFromRecents",
                language: language,
                en: "Remove from recents",
                ar: "إزالة من المسموعة مؤخرًا"
            )
        }
    }

    /// Resolves `HomeCardOptionsPlanModel` from Rust and ensures resolved user uploads can always be
    /// loved or added to playlists even when `reciterId` is nil/custom or `surahNumber` is nil.
    static func resolvedPlan(
        for input: HomeCardOptionsInputModel,
        engine: any BayaanEngineProtocol
    ) -> HomeCardOptionsPlanModel {
        let base = engine.resolveHomeCardOptions(input)
        guard base.isUpload, input.uploadResolved, input.variant == .recent else {
            return base
        }
        var actions = base.actions
        let hasLove = actions.contains { $0.id == .love }
        let hasCollection = actions.contains { $0.id == .collection }
        guard !hasLove || !hasCollection else {
            return base
        }
        let insertIdx = actions.firstIndex(where: { $0.id == .share || $0.id == .remove }) ?? actions.endIndex
        var additions: [HomeCardActionModel] = []
        if !hasLove {
            additions.append(
                HomeCardActionModel(
                    id: .love,
                    labelEn: input.isLoved ? "Remove from loved" : "Add to loved",
                    sfSymbol: input.isLoved ? "heart.fill" : "heart",
                    destructive: false
                )
            )
        }
        if !hasCollection {
            additions.append(
                HomeCardActionModel(
                    id: .collection,
                    labelEn: "Add to collection",
                    sfSymbol: "plus.circle",
                    destructive: false
                )
            )
        }
        actions.insert(contentsOf: additions, at: insertIdx)
        return HomeCardOptionsPlanModel(
            title: base.title,
            subtitle: base.subtitle,
            isUpload: base.isUpload,
            canAddToQueue: base.canAddToQueue,
            canUseReciter: base.canUseReciter,
            canUseRecitation: true,
            canShare: base.canShare,
            actions: actions
        )
    }
}

// MARK: - Home Card Options Sheet (`components/sheets/HomeCardOptionsSheet.tsx` 1:1)

public struct HomeCardOptionsRequest: Identifiable, Hashable, Sendable {
    public let id: String
    public let input: HomeCardOptionsInputModel
    public let reciterSlug: String?
    public let reciterImageUrl: String?
    public let recentEntryId: String?

    public init(
        id: String = UUID().uuidString,
        input: HomeCardOptionsInputModel,
        reciterSlug: String? = nil,
        reciterImageUrl: String? = nil,
        recentEntryId: String? = nil
    ) {
        self.id = id
        self.input = input
        self.reciterSlug = reciterSlug
        self.reciterImageUrl = reciterImageUrl
        self.recentEntryId = recentEntryId
    }
}

public struct HomeCardOptionsSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let request: HomeCardOptionsRequest
    public let engine: any BayaanEngineProtocol
    public let onAction: (HomeCardActionIdModel) -> Void

    public init(
        request: HomeCardOptionsRequest,
        engine: any BayaanEngineProtocol,
        onAction: @escaping (HomeCardActionIdModel) -> Void
    ) {
        self.request = request
        self.engine = engine
        self.onAction = onAction
    }

    public var body: some View {
        let plan = HomeCardActionLocalization.resolvedPlan(for: request.input, engine: engine)
        let normalActions = plan.actions.filter { !$0.destructive }
        let destructiveActions = plan.actions.filter { $0.destructive }

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            dismissAccessibilityIdentifier: "home_card_options_dismiss"
        ) {
            VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
                HStack(spacing: BayaanScale.ms(12)) {
                    HomeReciterPortraitView(
                        reciterId: request.input.reciterId,
                        slug: request.reciterSlug,
                        name: request.input.reciterName,
                        imageUrl: request.reciterImageUrl,
                        maxPixelSize: 180,
                        isUploadPlaceholder: plan.isUpload && request.reciterSlug == nil
                    )
                    .frame(width: BayaanScale.ms(48), height: BayaanScale.ms(48))
                    .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))

                    VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                        Text(plan.title)
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                        if let subtitle = plan.subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                                .foregroundStyle(theme.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, BayaanScale.ms(18))
                .padding(.top, BayaanScale.ms(4))

                if !normalActions.isEmpty {
                    BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                        ForEach(Array(normalActions.enumerated()), id: \.element.id) { index, action in
                            actionRow(action)
                            if index < normalActions.count - 1 {
                                BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                            }
                        }
                    }
                    .padding(.horizontal, BayaanScale.ms(16))
                }

                if !destructiveActions.isEmpty {
                    BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                        ForEach(Array(destructiveActions.enumerated()), id: \.element.id) { index, action in
                            actionRow(action)
                            if index < destructiveActions.count - 1 {
                                BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                            }
                        }
                    }
                    .padding(.horizontal, BayaanScale.ms(16))
                }
            }
            .padding(.bottom, BayaanScale.ms(20))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home_card_options_sheet")
        }
    }

    private func actionRow(_ action: HomeCardActionModel) -> some View {
        let tint: Color = action.destructive ? Color(bayaanHex: "#ff4444") : theme.text
        return Button {
            let actionId = action.id
            let callback = onAction
            dismiss()
            switch actionId {
            case .share, .collection, .reciter:
                // iOS drops UIActivityViewController / follow-up sheets / nav pushes presented
                // while this action sheet is still dismissing (`homeCardOptions.tsx:110,207,234`).
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(300))
                    callback(actionId)
                }
            default:
                callback(actionId)
            }
        } label: {
            HStack(spacing: BayaanScale.ms(12)) {
                Image(systemName: action.sfSymbol)
                    .font(.system(size: BayaanScale.ms(17), weight: .medium))
                    .foregroundStyle(tint)
                    .frame(width: BayaanScale.ms(22))
                Text(
                    HomeCardActionLocalization.label(
                        for: action,
                        input: request.input,
                        engine: engine,
                        language: language
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .medium, language: language))
                    .foregroundStyle(tint)
                Spacer()
            }
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(13))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home_card_option_\(action.id.rawValue)")
    }
}
