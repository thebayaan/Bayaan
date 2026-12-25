import BayaanCoreModels
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#endif

extension OrganizeRecitationSheetView {
    /// Nothing until a type is chosen; More Options only once a reciter is chosen.
    @ViewBuilder
    var typeSpecificFields: some View {
        if let uploadType = draft.uploadType {
            if uploadType == .surah {
                surahModeFields
            } else {
                otherModeFields
            }
            reciterPickerSection
            if selectedReciterDisplay != nil {
                moreOptionsSection
            }
        }
    }

    // MARK: - Surah Mode Fields

    @ViewBuilder
    private var surahModeFields: some View {
        sectionLabel(
            CollectionCategoryKind.t(
                engine,
                "sheets:organize.surah",
                fallback: "Surah",
                arFallback: "سورة",
                language: language
            )
        )
        .id(SearchField.surah)
        if let surah = selectedSurahMeta {
            HStack(spacing: BayaanScale.ms(10)) {
                Text(BayaanSurahCalligraphy.glyph(for: surah.id))
                    .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(20)))
                    .foregroundStyle(theme.text)
                Text(OrganizeSearch.surahLabel(surah, engine: engine, language: language))
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                Spacer()
                Button {
                    draft.selectSurah(nil)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(10))
            .background(theme.text.opacity(0.08), in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))
            .padding(.bottom, BayaanScale.ms(20))

            // Optional Verse Range (clamped 1..versesCount)
            sectionLabel(
                CollectionCategoryKind.t(
                    engine,
                    "sheets:organize.verseRangeOptional",
                    fallback: "Verse range (optional)",
                    arFallback: "نطاق الآيات (اختياري)",
                    language: language
                )
            )
            HStack(spacing: BayaanScale.ms(12)) {
                verseField(
                    CollectionCategoryKind.t(engine, "sheets:repeat.from", fallback: "From", arFallback: "من", language: language),
                    text: $draft.startVerseText,
                    versesCount: surah.versesCount
                )

                Text(
                    CollectionCategoryKind.t(engine, "sheets:repeat.to", fallback: "To", arFallback: "إلى", language: language)
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                    .foregroundStyle(theme.textSecondary)

                verseField(
                    engine.formatNumber(Int64(surah.versesCount)),
                    text: $draft.endVerseText,
                    versesCount: surah.versesCount
                )

                Text(
                    CollectionCategoryKind.tPlural(
                        engine,
                        "sheets:organize.ofVerses",
                        count: Int(surah.versesCount),
                        fallback: "of {{count}} verses",
                        arFallback: "من {{count}} آيات",
                        language: language
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                    .foregroundStyle(theme.textSecondary)
            }
            .padding(.bottom, BayaanScale.ms(24))
        } else {
            searchInputBox(
                placeholder: CollectionCategoryKind.t(
                    engine,
                    "sheets:organize.searchSurahs",
                    fallback: "Search surahs...",
                    arFallback: "ابحث عن سورة...",
                    language: language
                ),
                text: $surahQuery,
                field: .surah
            )
                .accessibilityIdentifier("organize_surah_search_field")
            if !filteredSurahs.isEmpty {
                VStack(spacing: 0) {
                    ForEach(filteredSurahs) { surah in
                        Button {
                            draft.selectSurah(surah.id)
                            surahQuery = ""
                        } label: {
                            HStack(spacing: BayaanScale.ms(10)) {
                                Text(BayaanSurahCalligraphy.glyph(for: surah.id))
                                    .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(20)))
                                    .foregroundStyle(theme.text)
                                resultText(
                                    OrganizeSearch.surahLabel(surah, engine: engine, language: language),
                                    detail: M5Formatting.surahMeaning(surah, language: language)
                                )
                                Spacer()
                            }
                            .padding(.horizontal, BayaanScale.ms(14))
                            .padding(.vertical, BayaanScale.ms(10))
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(theme.text.opacity(0.06)).frame(height: 1)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(theme.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                .padding(.top, BayaanScale.ms(6))
            }
            Spacer().frame(height: BayaanScale.ms(20))
        }

        // Recording Type (`studio` / `salah`)
        sectionLabel(
            CollectionCategoryKind.t(
                engine,
                "sheets:organize.recording",
                fallback: "Recording",
                arFallback: "التسجيل",
                language: language
            )
        )
        HStack(spacing: BayaanScale.ms(8)) {
            pillChip(
                CollectionCategoryKind.t(
                    engine,
                    "sheets:uploads.studio",
                    fallback: "Studio",
                    arFallback: "استوديو",
                    language: language
                ),
                systemImage: "mic",
                isSelected: draft.recordingType == .studio
            ) {
                draft.recordingType = draft.recordingType == .studio ? nil : .studio
            }
            pillChip(
                CollectionCategoryKind.t(
                    engine,
                    "sheets:uploads.salah",
                    fallback: "Salah",
                    arFallback: "صلاة",
                    language: language
                ),
                systemImage: "moon",
                isSelected: draft.recordingType == .salah
            ) {
                draft.recordingType = draft.recordingType == .salah ? nil : .salah
            }
        }
        .padding(.bottom, BayaanScale.ms(24))
    }

    // MARK: - Other Mode Fields

    @ViewBuilder
    private var otherModeFields: some View {
        sectionLabel(
            CollectionCategoryKind.t(
                engine,
                "sheets:organize.title",
                fallback: "Title",
                arFallback: "العنوان",
                language: language
            )
        )
        TextField(
            CollectionCategoryKind.t(
                engine,
                "sheets:organize.titlePlaceholder",
                fallback: "e.g., Morning Adhkar",
                arFallback: "مثال: أذكار الصباح",
                language: language
            ),
            text: $draft.title
        )
            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
            .foregroundStyle(theme.text)
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(12))
            .background(theme.text.opacity(0.06), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
            .onChange(of: draft.title) { _, val in
                let limited = OrganizeUploadDraft.limitedTitle(val)
                if limited != val { draft.title = limited }
            }
            .padding(.bottom, BayaanScale.ms(20))
            .accessibilityIdentifier("organize_title_field")

        sectionLabel(
            CollectionCategoryKind.t(
                engine,
                "sheets:organize.category",
                fallback: "Category",
                arFallback: "الفئة",
                language: language
            )
        )
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: BayaanScale.ms(8)) {
                ForEach(UserUploadCategoryKind.allCases, id: \.self) { cat in
                    pillChip(
                        BayaanUploadMetadataOptions.localizedCategory(
                            cat,
                            forOrganize: true,
                            engine: engine,
                            language: language
                        ),
                        isSelected: draft.category == cat
                    ) {
                        draft.toggleCategory(cat)
                    }
                }
            }
        }
        .padding(.bottom, BayaanScale.ms(24))
    }

    // MARK: - Reciter Picker Section

    @ViewBuilder
    private var reciterPickerSection: some View {
        sectionLabel(
            CollectionCategoryKind.t(
                engine,
                "sheets:mushafPlayer.reciter",
                fallback: "Reciter",
                arFallback: "القارئ",
                language: language
            )
        )
        .id(SearchField.reciter)
        if let recName = selectedReciterDisplay {
            HStack(spacing: BayaanScale.ms(10)) {
                CollectionProfileIconView(size: BayaanScale.ms(18), color: theme.text, filled: true)
                Text(recName)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                Spacer()
                Button {
                    draft.clearReciter()
                    showMoreOptions = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(10))
            .background(theme.text.opacity(0.08), in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))
            .padding(.bottom, BayaanScale.ms(24))
        } else {
            searchInputBox(
                placeholder: CollectionCategoryKind.t(
                    engine,
                    "sheets:organize.searchReciters",
                    fallback: "Search reciters...",
                    arFallback: "ابحث عن قارئ...",
                    language: language
                ),
                text: $reciterQuery,
                field: .reciter
            )
                .accessibilityIdentifier("organize_reciter_search_field")
            let trimmed = reciterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                VStack(spacing: 0) {
                    // Inline Create Custom Reciter option (`OrganizeRecitationSheet.tsx`)
                    if !collectionStore.customReciters.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                        Button {
                            draft.selectNewReciter(name: trimmed)
                            showMoreOptions = false
                            reciterQuery = ""
                        } label: {
                            HStack(spacing: BayaanScale.ms(8)) {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(theme.readableAccent())
                                Text(
                                    CollectionCategoryKind.tWith(
                                        engine,
                                        "sheets:organize.createReciter",
                                        params: [TranslationParam(key: "name", value: trimmed)],
                                        fallback: "Create \"{{name}}\"",
                                        arFallback: "إنشاء «{{name}}»",
                                        language: language
                                    )
                                )
                                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                    .foregroundStyle(theme.readableAccent())
                                Spacer()
                            }
                            .padding(.horizontal, BayaanScale.ms(14))
                            .padding(.vertical, BayaanScale.ms(10))
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(theme.text.opacity(0.06)).frame(height: 1)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(filteredReciters) { rec in
                        Button {
                            draft.selectReciter(id: rec.id)
                            reciterQuery = ""
                        } label: {
                            HStack(spacing: BayaanScale.ms(10)) {
                                ReciterAvatarView(name: rec.name, imageUrl: rec.imageUrl, size: 30)
                                Text(language == .ar ? (rec.nameArabic ?? rec.name) : rec.name)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                                    .foregroundStyle(theme.text)
                                Spacer()
                            }
                            .padding(.horizontal, BayaanScale.ms(14))
                            .padding(.vertical, BayaanScale.ms(10))
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(theme.text.opacity(0.06)).frame(height: 1)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(filteredCustomReciters) { custom in
                        Button {
                            draft.selectCustomReciter(id: custom.id)
                            showMoreOptions = false
                            reciterQuery = ""
                        } label: {
                            HStack(spacing: BayaanScale.ms(10)) {
                                CollectionProfileIconView(size: BayaanScale.ms(18), color: theme.textSecondary, filled: true)
                                resultText(
                                    custom.name,
                                    detail: CollectionCategoryKind.t(
                                        engine,
                                        "sheets:organize.customReciter",
                                        fallback: "Custom reciter",
                                        arFallback: "قارئ مخصّص",
                                        language: language
                                    )
                                )
                                Spacer()
                            }
                            .padding(.horizontal, BayaanScale.ms(14))
                            .padding(.vertical, BayaanScale.ms(10))
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(theme.text.opacity(0.06)).frame(height: 1)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(theme.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                .padding(.top, BayaanScale.ms(6))
            }
            Spacer().frame(height: BayaanScale.ms(20))
        }
    }

    // MARK: - Collapsible More Options (21 Rewayat + 4 Styles)

    @ViewBuilder
    private var moreOptionsSection: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                showMoreOptions.toggle()
            }
        } label: {
            HStack {
                Text(
                    CollectionCategoryKind.t(
                        engine,
                        "sheets:organize.moreOptions",
                        fallback: "More Options",
                        arFallback: "خيارات إضافية",
                        language: language
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                Spacer()
                Image(systemName: showMoreOptions ? "chevron.up" : "chevron.down")
                    .font(.system(size: BayaanScale.ms(13), weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
            }
            .padding(.vertical, BayaanScale.ms(10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        if showMoreOptions {
            VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
                sectionLabel(
                    CollectionCategoryKind.t(
                        engine,
                        "sheets:organize.rewayah",
                        fallback: "Rewayah",
                        arFallback: "الرواية",
                        language: language
                    )
                )
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: BayaanScale.ms(8)) {
                        ForEach(BayaanUploadMetadataOptions.rewayat21, id: \.raw) { rew in
                            pillChip(
                                collectionRewayahEntryDisplayName(
                                    slug: rew.slug,
                                    rawFallback: rew.raw,
                                    engine: engine,
                                    language: language
                                ),
                                isSelected: draft.rewayah == rew.raw
                            ) {
                                draft.rewayah = rew.raw
                            }
                        }
                    }
                }

                sectionLabel(
                    CollectionCategoryKind.t(
                        engine,
                        "sheets:organize.style",
                        fallback: "Style",
                        arFallback: "الأسلوب",
                        language: language
                    )
                )
                HStack(spacing: BayaanScale.ms(8)) {
                    ForEach(BayaanUploadMetadataOptions.styles4, id: \.id) { style in
                        pillChip(
                            collectionRecitationStyleDisplayName(
                                style.id,
                                engine: engine,
                                language: language
                            ),
                            isSelected: draft.style == style.id
                        ) {
                            draft.style = style.id
                        }
                    }
                }
            }
            .padding(.bottom, BayaanScale.ms(16))
        }
    }
}
