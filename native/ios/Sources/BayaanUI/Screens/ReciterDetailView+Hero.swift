import BayaanCoreModels
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#endif

extension ReciterDetailView {
    // MARK: - Phone `ReciterHeader` (`ReciterHeader/index.tsx` 1:1 — Flat Solid Background, ZERO Gradient/Blur!)

    var phoneReciterHeader: some View {
        let metaText = reciterMetaSummary

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: BayaanScale.ms(10)) {
                ReciterPortraitFillView(
                    name: resolvedReciter.name,
                    slug: resolvedReciter.slug,
                    imageUrl: resolvedReciter.imageUrl
                )
                .frame(width: BayaanScale.ms(48), height: BayaanScale.ms(48))
                .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))

                if !metaText.isEmpty {
                    Text(metaText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }
            }

            Text(reciterDisplayName)
                .font(BayaanFont.ui(size: BayaanScale.ms(32), weight: .heavy, language: language))
                .tracking(BayaanTypographyRegistry.safeTracking(-0.5, for: language))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.leading)
                .lineLimit(3)
                .padding(.top, BayaanScale.ms(8))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, BayaanScale.ms(20))
        .padding(.top, BayaanScale.ms(8))
        .padding(.bottom, BayaanScale.ms(4))
        .background(theme.background)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("reciter_header")
    }

    private var reciterMetaSummary: String {
        let surahCount = M5Formatting.countUniqueSurahs(for: resolvedReciter)
        let streams = sortedRewayat.isEmpty ? resolvedReciter.rewayat : sortedRewayat
        let rewayatCount = M5Formatting.countUniqueRewayat(in: streams)
        var parts: [String] = []
        if surahCount > 0 {
            parts.append(
                M5Formatting.surahCountLabel(
                    surahCount,
                    engine: engine,
                    language: language,
                    key: "player:reciterProfile.surahCount"
                )
            )
        }
        if rewayatCount > 0 {
            parts.append(
                M5Formatting.rewayatCountLabel(
                    rewayatCount,
                    engine: engine,
                    language: language,
                    key: "player:reciterProfile.rewayatCount"
                )
            )
        }
        return parts.joined(separator: " · ")
    }

    /// Exact 1:1 port of `ActionButtons/index.tsx:21-55` `StableLabel`:
    /// stacks hidden sizing copies of every label variant inside a centered `ZStack` so
    /// the slot width stays locked to the longest label and toggling never shifts icons.
    @ViewBuilder
    private func stableActionLabel(labels: [String], active: String) -> some View {
        ZStack {
            ForEach(labels, id: \.self) { candidate in
                Text(candidate)
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .bold, language: language))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .hidden()
                    .accessibilityHidden(true)
            }

            Text(active)
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .bold, language: language))
                .foregroundStyle(theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    // MARK: - Phone `ActionButtons` (`ActionButtons/index.tsx` 1:1)

    var phoneActionButtons: some View {
        let isFav = collectionStore.favoriteReciterIds.contains(resolvedReciter.id)
        let dlStats = activeDownloadStats
        let playAllLabel = BayaanLocalizedText.t(
            engine,
            "player:reciterProfile.playAll",
            language: language,
            en: "Play all",
            ar: "تشغيل الكل"
        )
        let shuffleLabel = BayaanLocalizedText.t(
            engine,
            "common:actions.shuffle",
            language: language,
            en: "Shuffle",
            ar: "تشغيل عشوائي"
        )
        let favLabel = BayaanLocalizedText.t(
            engine,
            "player:reciterProfile.favorite",
            language: language,
            en: "Favorite",
            ar: "المفضلة"
        )
        let favdLabel = BayaanLocalizedText.t(
            engine,
            "player:reciterProfile.favorited",
            language: language,
            en: "Favorited",
            ar: "في المفضلة"
        )
        let dlLabel = BayaanLocalizedText.t(
            engine,
            "common:actions.download",
            language: language,
            en: "Download",
            ar: "تنزيل"
        )
        let dldLabel = BayaanLocalizedText.t(
            engine,
            "player:reciterProfile.downloaded",
            language: language,
            en: "Downloaded",
            ar: "تم التنزيل"
        )
        let pctValue = engine.formatNumber(Int64((dlStats.progress * 100).rounded()))
        let pctLabel = BayaanLocalizedText.tWith(
            engine,
            "sheets:percent",
            params: [TranslationParam(key: "value", value: pctValue)],
            language: language,
            en: "\(pctValue)%",
            ar: "\(pctValue)٪"
        )

        return VStack(spacing: BayaanScale.ms(8)) {
            // Full-width solid `Play all` button (`h = ms(50), r = ms(12)`)
            Button {
                playAll(shuffled: false)
            } label: {
                HStack(spacing: BayaanScale.ms(8)) {
                    BayaanIconView(.play, size: BayaanScale.ms(15), color: theme.background)
                    Text(playAllLabel)
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .heavy, language: language))
                        .foregroundStyle(theme.background)
                }
                .frame(maxWidth: .infinity)
                .frame(height: BayaanScale.ms(50))
                .background(
                    theme.text,
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                )
            }
            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.98))
            .accessibilityIdentifier("reciter_play_all_button")

            // 3 equal outlined secondary buttons (`h = ms(44), r = ms(12)`)
            HStack(spacing: BayaanScale.ms(8)) {
                // 1. Shuffle
                Button {
                    playAll(shuffled: true)
                } label: {
                    HStack(spacing: BayaanScale.ms(5)) {
                        BayaanIconView(.shuffle, size: BayaanScale.ms(15), color: theme.text)
                        Text(shuffleLabel)
                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .bold, language: language))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.horizontal, BayaanScale.ms(8))
                    .frame(maxWidth: .infinity)
                    .frame(height: BayaanScale.ms(44))
                    .overlay(
                        RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            .strokeBorder(theme.text.opacity(0.16), lineWidth: 1)
                    )
                }
                .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.96))
                .accessibilityIdentifier("reciter_shuffle_button")

                // 2. Favorite (`#FFD700` active star)
                Button {
                    #if os(iOS)
                    BayaanHaptics.impact(.light)
                    #endif
                    collectionStore.toggleFavoriteReciter(resolvedReciter.id)
                } label: {
                    HStack(spacing: BayaanScale.ms(5)) {
                        BayaanExtendedIconView(
                            isFav ? .ioniconsStarFilled : .ioniconsStarOutline,
                            size: BayaanScale.ms(15),
                            color: isFav ? Color(bayaanHex: Self.goldStarHex) : theme.text
                        )
                        stableActionLabel(
                            labels: [favLabel, favdLabel],
                            active: isFav ? favdLabel : favLabel
                        )
                    }
                    .padding(.horizontal, BayaanScale.ms(8))
                    .frame(maxWidth: .infinity)
                    .frame(height: BayaanScale.ms(44))
                    .overlay(
                        RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            .strokeBorder(theme.text.opacity(0.16), lineWidth: 1)
                    )
                }
                .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.96))
                .accessibilityValue(isFav ? favdLabel : favLabel)
                .accessibilityIdentifier("reciter_favorite_button")

                // 3. Download All (with `M5CircularProgressRing` / `Downloaded` state)
                Button {
                    handleDownloadAllTap()
                } label: {
                    HStack(spacing: BayaanScale.ms(5)) {
                        if dlStats.isDownloading {
                            M5CircularProgressRing(
                                progress: dlStats.progress,
                                size: BayaanScale.ms(15),
                                strokeWidth: BayaanScale.ms(1.8),
                                color: theme.text
                            )
                        } else if dlStats.allDownloaded {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: BayaanScale.ms(16)))
                                .foregroundStyle(theme.text)
                        } else {
                            BayaanIconView(.download, size: BayaanScale.ms(16), color: theme.text)
                        }

                        stableActionLabel(
                            labels: dlStats.isDownloading
                                ? [dlLabel, dldLabel, pctLabel]
                                : [dlLabel, dldLabel],
                            active: dlStats.isDownloading ? pctLabel : (dlStats.allDownloaded ? dldLabel : dlLabel)
                        )
                    }
                    .padding(.horizontal, BayaanScale.ms(8))
                    .frame(maxWidth: .infinity)
                    .frame(height: BayaanScale.ms(44))
                    .overlay(
                        RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            .strokeBorder(theme.text.opacity(0.16), lineWidth: 1)
                    )
                }
                .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.96))
                .accessibilityIdentifier("reciter_download_all_button")
            }
        }
    }

    // MARK: - iPad `TabletReciterHero` (`TabletReciterHero.tsx` 1:1)

    enum TabletHeroLayoutMode {
        case row
        case column
    }

    func tabletHeroView(viewportWidth: CGFloat, layout: TabletHeroLayoutMode) -> some View {
        let photoSize: CGFloat = viewportWidth >= Self.expandedHeroMinWidth ? 240 : 200
        let isFav = collectionStore.favoriteReciterIds.contains(resolvedReciter.id)
        let dlStats = activeDownloadStats
        let metaText = reciterMetaSummary

        let avatar = ReciterPortraitFillView(
            name: resolvedReciter.name,
            slug: resolvedReciter.slug,
            imageUrl: resolvedReciter.imageUrl
        )
        .frame(width: photoSize, height: photoSize)
        .clipShape(Circle())
        .overlay(Circle().stroke(theme.text.opacity(0.08), lineWidth: 1))

        let reciterOverlineRaw = BayaanLocalizedText.t(
            engine,
            "common:terms.reciter",
            language: language,
            en: "Reciter",
            ar: "القارئ"
        )
        let reciterOverline = language.isRTL ? reciterOverlineRaw : reciterOverlineRaw.uppercased()
        let tabletPlayAllLabel = BayaanLocalizedText.t(
            engine,
            "player:reciterProfile.playAll",
            language: language,
            en: "Play all",
            ar: "تشغيل الكل"
        )
        let tabletShuffleLabel = BayaanLocalizedText.t(
            engine,
            "common:actions.shuffle",
            language: language,
            en: "Shuffle",
            ar: "تشغيل عشوائي"
        )
        let tabletFavoriteLabel = BayaanLocalizedText.t(
            engine,
            "player:reciterProfile.favorite",
            language: language,
            en: "Favorite",
            ar: "المفضلة"
        )
        let tabletDownloadAllLabel = BayaanLocalizedText.t(
            engine,
            "collection:lovedScreen.downloadAll",
            language: language,
            en: "Download All",
            ar: "تنزيل الكل"
        )

        let details = VStack(alignment: .leading, spacing: 6) {
            Text(reciterOverline)
                .font(BayaanFont.ui(size: 12, weight: .bold, language: language))
                .tracking(BayaanTypographyRegistry.safeTracking(0.8, for: language))
                .foregroundStyle(theme.textSecondary)

            Text(reciterDisplayName)
                .font(BayaanFont.ui(size: 34, weight: .heavy, language: language))
                .tracking(BayaanTypographyRegistry.safeTracking(-0.6, for: language))
                .foregroundStyle(theme.text)
                .lineLimit(2)

            if !metaText.isEmpty {
                Text(metaText)
                    .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
            }

            HStack(spacing: 10) {
                Button {
                    playAll(shuffled: false)
                } label: {
                    HStack(spacing: 8) {
                        BayaanIconView(.play, size: 15, color: theme.background)
                        Text(tabletPlayAllLabel)
                            .font(BayaanFont.ui(size: 15, weight: .bold, language: language))
                            .foregroundStyle(theme.background)
                    }
                    .padding(.horizontal, 22)
                    .frame(minWidth: 140, minHeight: 44)
                    .background(theme.text, in: Capsule())
                }
                .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.96))
                .accessibilityIdentifier("reciter_play_all_button")

                Button {
                    playAll(shuffled: true)
                } label: {
                    HStack(spacing: 8) {
                        BayaanIconView(.shuffle, size: 15, color: theme.text)
                        Text(tabletShuffleLabel)
                            .font(BayaanFont.ui(size: 15, weight: .bold, language: language))
                            .foregroundStyle(theme.text)
                    }
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .background(theme.text.opacity(0.06), in: Capsule())
                    .overlay(Capsule().stroke(theme.text.opacity(0.16), lineWidth: 1))
                }
                .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.96))
                .accessibilityIdentifier("reciter_shuffle_button")

                Button {
                    collectionStore.toggleFavoriteReciter(resolvedReciter.id)
                } label: {
                    BayaanExtendedIconView(
                        isFav ? .ioniconsStarFilled : .ioniconsStarOutline,
                        size: 20,
                        color: isFav ? Color(bayaanHex: Self.goldStarHex) : theme.text
                    )
                    .frame(width: 44, height: 44)
                    .background(theme.text.opacity(0.06), in: Circle())
                    .overlay(Circle().stroke(theme.text.opacity(0.16), lineWidth: 1))
                }
                .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.95))
                .accessibilityLabel(tabletFavoriteLabel)
                .accessibilityIdentifier("reciter_favorite_button")

                Button {
                    handleDownloadAllTap()
                } label: {
                    Group {
                        if dlStats.isDownloading {
                            M5CircularProgressRing(
                                progress: dlStats.progress,
                                size: 20,
                                strokeWidth: 2,
                                color: theme.text
                            )
                        } else if dlStats.allDownloaded {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 21))
                                .foregroundStyle(theme.text)
                        } else {
                            BayaanIconView(.download, size: 19, color: theme.text)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .background(theme.text.opacity(0.06), in: Circle())
                    .overlay(Circle().stroke(theme.text.opacity(0.16), lineWidth: 1))
                }
                .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.95))
                .accessibilityLabel(tabletDownloadAllLabel)
                .accessibilityIdentifier("reciter_download_all_button")
            }
            .padding(.top, 10)
        }

        return Group {
            if layout == .column {
                VStack(alignment: .leading, spacing: 20) {
                    avatar
                    details
                }
                .padding(.horizontal, 28)
                .padding(.top, 20)
                .padding(.bottom, 24)
            } else {
                HStack(alignment: .center, spacing: 28) {
                    avatar
                    details
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 24)
                .padding(.top, 14)
                .padding(.bottom, 20)
            }
        }
        .background(theme.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reciter_header")
    }
}
