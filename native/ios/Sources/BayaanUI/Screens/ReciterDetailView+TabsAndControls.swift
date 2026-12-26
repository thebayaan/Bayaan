import BayaanCoreModels
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#endif

extension ReciterDetailView {
    // MARK: - `RewayatTabBar` (`RewayatTabBar.tsx` 1:1 — `forceLTR`, Tab 0 = My Uploads, Tabs 1..N = Rust-Sorted Rewayat)

    private func localizedRewayatTabTitle(_ rew: CatalogRewayatStream) -> String {
        let fallback = rew.displayName.isEmpty ? rew.rawName : rew.displayName
        let base = M5Formatting.localizedRewayahName(
            slug: rew.slug,
            fallback: fallback,
            engine: engine,
            language: language
        )
        let trimmedRaw = rew.rawStyle.trimmingCharacters(in: .whitespacesAndNewlines)
        let styleLabel: String
        if trimmedRaw.isEmpty {
            styleLabel = M5Formatting.localizedRecitationStyle(
                rew.style,
                engine: engine,
                language: language
            )
        } else {
            styleLabel = M5Formatting.localizedRecitationStyleRaw(
                trimmedRaw,
                engine: engine,
                language: language
            )
        }
        return styleLabel.isEmpty ? base : "\(base) · \(styleLabel)"
    }

    /// `selected` is the tab of the page, or of the search over it.
    func rewayatTabBar(selected: Int, inSearch: Bool) -> some View {
        ScrollViewReader { proxy in
            rewayatTabStrip(selected: selected, inSearch: inSearch)
                .onAppear { proxy.scrollTo(selected, anchor: .center) }
                .onChange(of: selected) { _, index in
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        proxy.scrollTo(index, anchor: .center)
                    }
                }
                .onChange(of: sortedRewayat) { _, _ in
                    // The new tabs are laid out only after this update.
                    Task { @MainActor in
                        proxy.scrollTo(selected, anchor: .center)
                    }
                }
        }
        // My Uploads stays leftmost in Arabic, as in RN (`forceLTR`).
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reciter_rewayat_tab_bar")
    }

    private func rewayatTabStrip(selected: Int, inSearch: Bool) -> some View {
        let myUploadsTitle = BayaanLocalizedText.t(
            engine,
            "player:reciterProfile.myUploads",
            language: language,
            en: "My Uploads",
            ar: "تلاواتي"
        )
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: BayaanScale.ms(4)) {
                // Index 0: My Uploads tab
                rewayatTabItem(
                    index: 0,
                    selected: selected,
                    inSearch: inSearch,
                    title: myUploadsTitle,
                    accessibilityId: "reciter_tab_uploads"
                )

                // Indices 1..N: Rust-sorted Rewayat streams
                ForEach(Array(sortedRewayat.enumerated()), id: \.element.id) { idx, rew in
                    rewayatTabItem(
                        index: idx + 1,
                        selected: selected,
                        inSearch: inSearch,
                        title: localizedRewayatTabTitle(rew),
                        accessibilityId: "reciter_tab_\(rew.id)"
                    )
                    .contextMenu { rewayatInfoMenu }
                }
            }
            .padding(.horizontal, BayaanScale.ms(16))
        }
    }

    @ViewBuilder
    private var rewayatInfoMenu: some View {
        if let sheetCoordinator, !sortedRewayat.isEmpty {
            Button {
                sheetCoordinator.present(
                    .rewayatInfo(
                        rewayat: sortedRewayat,
                        selectedId: activeRewayat?.id,
                        onSelect: { selectedId in
                            if let matchIdx = sortedRewayat.firstIndex(where: { $0.id == selectedId }) {
                                selectTab(matchIdx + 1)
                            }
                        }
                    )
                )
            } label: {
                Label(
                    BayaanLocalizedText.t(
                        engine,
                        "sheets:rewayatInfo.title",
                        language: language,
                        en: "About Rewayat",
                        ar: "عن الروايات"
                    ),
                    systemImage: "info.circle"
                )
            }
        }
    }

    private func rewayatTabItem(
        index: Int,
        selected: Int,
        inSearch: Bool,
        title: String,
        accessibilityId: String
    ) -> some View {
        let isSelected = selected == index

        return Button {
            selectTab(index)
        } label: {
            ZStack {
                Text(title)
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(13),
                        weight: .bold,
                        language: language
                    ))
                    .lineLimit(1)
                    .hidden()
                    .accessibilityHidden(true)

                Text(title)
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(13),
                        weight: isSelected ? .bold : .medium,
                        language: language
                    ))
                    .foregroundStyle(isSelected ? theme.text : theme.textSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, BayaanScale.ms(12))
                .padding(.top, BayaanScale.ms(10))
                .padding(.bottom, BayaanScale.ms(12))
                .overlay(alignment: .bottom) {
                    if isSelected {
                        GeometryReader { geo in
                            let targetWidth = max(1, geo.size.width * 0.80)
                            RoundedRectangle(cornerRadius: 0.5, style: .circular)
                                .fill(theme.text)
                                .frame(width: 1, height: BayaanScale.ms(2.5))
                                .scaleEffect(x: targetWidth, y: 1, anchor: .center)
                                .frame(width: targetWidth, height: BayaanScale.ms(2.5))
                                .matchedGeometryEffect(
                                    id: inSearch ? "reciterSearchUnderline" : "reciterRewayatUnderline",
                                    in: tabUnderlineNamespace
                                )
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                                .padding(.bottom, max(0, BayaanScale.ms(2) - 0.34))
                        }
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(accessibilityId)
        .id(index)
    }

    // MARK: - Controls Bar (`h: ms(40)` — Asc/Desc/Rev text-only + Loved Heart Filter + Grid/List Toggle)

    var controlsBar: some View {
        HStack(spacing: 0) {
            if pageTabIndex != 0 {
                HStack(spacing: BayaanScale.ms(8)) {
                    ForEach(SurahBrowseSortOption.allCases) { option in
                        let isActive = sortOption == option
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                sortOption = option
                            }
                            persistSortOption(option)
                        } label: {
                            Text(option.localizedLabel(language: language))
                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                                .foregroundStyle(isActive ? theme.text : theme.textSecondary)
                                .padding(.leading, BayaanScale.ms(4))
                                .padding(.horizontal, BayaanScale.ms(6))
                                .padding(.vertical, BayaanScale.ms(6))
                                .background(
                                    isActive ? theme.text.opacity(0.08) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("reciter_sort_\(option.rawValue)")
                    }
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 0) {
                // Loved-only Heart Filter Toggle (always filled, red when active)
                Button {
                    #if os(iOS)
                    BayaanHaptics.impact(.light)
                    #endif
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.55)) {
                        lovedOnlyFilter.toggle()
                        lovedHeartScale = 1.2
                    }
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 140_000_000)
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.7)) {
                            lovedHeartScale = 1.0
                        }
                    }
                } label: {
                    BayaanIconView(
                        .heart,
                        size: BayaanScale.ms(22),
                        color: lovedOnlyFilter ? theme.error : theme.textSecondary,
                        filled: true
                    )
                    .scaleEffect(lovedHeartScale)
                    .padding(.horizontal, BayaanScale.ms(6))
                    .padding(.vertical, BayaanScale.ms(6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, BayaanScale.ms(4))
                .padding(.trailing, BayaanScale.ms(15))
                .accessibilityLabel(
                    BayaanLocalizedText.t(
                        engine,
                        "collection:collectionScreen.loved",
                        language: language,
                        en: "Loved",
                        ar: "المحبّبة"
                    )
                )
                .accessibilityValue(
                    lovedOnlyFilter
                        ? (language == .ar ? "مفعّل" : "On")
                        : (language == .ar ? "متوقف" : "Off")
                )
                .accessibilityIdentifier("reciter_loved_filter_button")

                // Card / List View Mode Toggle (`ms(16)` flush with `ms(16)` trailing margin matching `ReciterProfile.tsx:1456`)
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        let next: SurahBrowseViewMode = (viewMode == .card) ? .list : .card
                        viewMode = next
                        persistViewMode(next)
                    }
                } label: {
                    M5FeatherIconView(
                        viewMode == .card ? .list : .grid,
                        size: BayaanScale.ms(16),
                        color: theme.text
                    )
                    .padding(.vertical, BayaanScale.ms(6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    viewMode == .card
                        ? (language == .ar ? "التبديل إلى عرض القائمة" : "Switch to list view")
                        : (language == .ar ? "التبديل إلى عرض البطاقات" : "Switch to card grid")
                )
                .accessibilityIdentifier("reciter_view_mode_toggle")
            }
        }
        .frame(height: BayaanScale.ms(40))
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.vertical, BayaanScale.ms(2))
    }
}
