import BayaanCoreModels
import SwiftUI

// MARK: - Follow Along Explainer (`FollowAlongSheet.tsx`)

/// Every reciter with verse timings; a tap opens the reciter's page.
struct PlayerFollowAlongExplainer: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let engine: any BayaanEngineProtocol
    let onSelect: (String) -> Void

    @State private var reciters: [CatalogReciter] = []

    var body: some View {
        PlayerFlushActionSheet(
            title: tr("sheets:followAlong.title", en: "Follow Along", ar: "المتابعة مع التلاوة"),
            usesScrollFallback: false
        ) {
            VStack(spacing: 0) {
                Text(
                    tr(
                        "sheets:followAlong.description",
                        en: "Verse-by-verse playback is not supported by the current reciter. Try one of these reciters instead:",
                        ar: "القارئ الحالي لا يدعم التشغيل آيةً بآية. جرّب أحد هؤلاء القرّاء بدلًا منه:"
                    )
                )
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: language))
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, BayaanScale.ms(20))
                .padding(.vertical, BayaanScale.ms(16))
                .accessibilityIdentifier("follow_along_description")

                reciterList
                    // Shrinks to the room a landscape phone leaves, so every row stays reachable.
                    .frame(minHeight: 0, idealHeight: listHeight, maxHeight: listHeight)
                    .padding(.bottom, BayaanScale.ms(20))
            }
        }
        .onAppear {
            reciters = BayaanFollowAlongSheetView.supportedReciters(engine: engine, language: language)
        }
    }

    private var listHeight: CGFloat {
        // `ReciterItemRowView` is an `ms(50)` portrait with `ms(8)` above and below it.
        min(CGFloat(reciters.count) * BayaanScale.ms(66), BayaanScale.ms(400))
    }

    private var reciterList: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(reciters) { reciter in
                    Button {
                        onSelect(reciter.id)
                    } label: {
                        ReciterItemRowView(
                            reciter: reciter,
                            engine: engine,
                            accessibilityIdPrefix: "follow_along_reciter"
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }
}
