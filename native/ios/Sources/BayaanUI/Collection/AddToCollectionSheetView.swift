import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - 1. Add To Collection Sheet (`components/sheets/AddToCollectionSheet.tsx` 1:1)

public struct AddToCollectionSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let engine: (any BayaanEngineProtocol)?
    public let onUploadRecitation: () -> Void
    public let onCreatePlaylist: () -> Void
    public let onAddFavoriteReciter: () -> Void

    public init(
        engine: (any BayaanEngineProtocol)? = nil,
        onUploadRecitation: @escaping () -> Void,
        onCreatePlaylist: @escaping () -> Void,
        onAddFavoriteReciter: @escaping () -> Void
    ) {
        self.engine = engine
        self.onUploadRecitation = onUploadRecitation
        self.onCreatePlaylist = onCreatePlaylist
        self.onAddFavoriteReciter = onAddFavoriteReciter
    }

    public var body: some View {
        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true
        ) {
            VStack(spacing: 0) {
                Text(
                    CollectionCategoryKind.tOpt(
                        engine,
                        "sheets:addToCollection.title",
                        language: language,
                        en: "Add to Collection",
                        ar: "إضافة إلى مكتبتي"
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .padding(.top, BayaanScale.ms(4))
                    .padding(.bottom, BayaanScale.ms(14))

                BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(12)) {
                    optionRow(
                        id: "upload",
                        title: CollectionCategoryKind.tOpt(
                            engine,
                            "sheets:addToCollection.uploadRecitation",
                            language: language,
                            en: "Upload Recitation",
                            ar: "رفع تلاوة"
                        ),
                        accessibilityId: "add_to_collection_upload"
                    ) {
                        BayaanSheetVectorIcon(.featherMic, size: BayaanScale.ms(18), color: theme.text)
                    } action: {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
                            onUploadRecitation()
                        }
                    }

                    BayaanSheetCardDivider(textColor: theme.text, horizontalInset: BayaanScale.ms(14))

                    optionRow(
                        id: "playlist",
                        title: CollectionCategoryKind.tOpt(
                            engine,
                            "sheets:addToCollection.createPlaylist",
                            language: language,
                            en: "Create New Playlist",
                            ar: "إنشاء قائمة تشغيل جديدة"
                        ),
                        accessibilityId: "add_to_collection_playlist"
                    ) {
                        BayaanIconView(.playlist, size: BayaanScale.ms(18), color: theme.text)
                    } action: {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
                            onCreatePlaylist()
                        }
                    }

                    BayaanSheetCardDivider(textColor: theme.text, horizontalInset: BayaanScale.ms(14))

                    optionRow(
                        id: "reciter",
                        title: CollectionCategoryKind.tOpt(
                            engine,
                            "sheets:addToCollection.addFavoriteReciter",
                            language: language,
                            en: "Add Favorite Reciter",
                            ar: "إضافة قارئ مفضّل"
                        ),
                        accessibilityId: "add_to_collection_reciter"
                    ) {
                        BayaanIconView(.star, size: BayaanScale.ms(18), color: theme.text)
                    } action: {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
                            onAddFavoriteReciter()
                        }
                    }
                }
            }
            .padding(.horizontal, BayaanScale.ms(20))
            .padding(.bottom, BayaanScale.ms(32))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("add_to_collection_sheet")
    }

    private func optionRow<Icon: View>(
        id: String,
        title: String,
        accessibilityId: String,
        @ViewBuilder icon: () -> Icon,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: BayaanScale.ms(10)) {
                icon()
                    .frame(width: 22, height: 22)
                Text(title)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                Spacer()
            }
            .padding(.vertical, BayaanScale.ms(11))
            .padding(.horizontal, BayaanScale.ms(14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityId)
    }
}

// MARK: - 2. Create / Edit Playlist Sheet (`components/sheets/CreatePlaylistSheet.tsx` 1:1)

public struct CreatePlaylistSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let engine: (any BayaanEngineProtocol)?
    public let isEditMode: Bool
    public let initialName: String
    public let onSave: (_ name: String, _ colorHex: String) -> Void

    @State private var playlistName: String
    @State private var selectedColorHex: String
    @FocusState private var nameFieldFocused: Bool

    public init(
        engine: (any BayaanEngineProtocol)? = nil,
        isEditMode: Bool = false,
        initialName: String = "",
        initialColorHex: String,
        onSave: @escaping (_ name: String, _ colorHex: String) -> Void
    ) {
        self.engine = engine
        self.isEditMode = isEditMode
        self.initialName = initialName
        self.onSave = onSave
        self._playlistName = State(initialValue: initialName)
        self._selectedColorHex = State(initialValue: initialColorHex)
    }

    private var trimmedName: String {
        playlistName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // The database limit counts Unicode scalars, so a letter and its vowel mark count as two.
    private var canSave: Bool {
        !trimmedName.isEmpty && trimmedName.unicodeScalars.count <= UserCollectionStore.maxPlaylistNameLength
    }

    private var charCountText: String {
        let current = playlistName.unicodeScalars.count
        let limit = UserCollectionStore.maxPlaylistNameLength
        guard let engine else {
            let raw = language == .ar ? "\(current)/\(limit) حرف" : "\(current)/\(limit) characters"
            return ListeningFormatting.localizeDigits(raw, language: language)
        }
        return CollectionCategoryKind.tWith(
            engine,
            "home:input.characterCount",
            params: [
                TranslationParam(key: "current", value: "\(current)"),
                TranslationParam(key: "max", value: "\(limit)"),
            ],
            fallback: "{{current}}/{{max}} characters",
            arFallback: "{{current}}/{{max}} حرف",
            language: language
        )
    }

    private var charCountColor: Color {
        playlistName.unicodeScalars.count > 45 ? Color(bayaanHex: "#EF4444") : theme.textTertiary
    }

    private static let colorNames: [String: (key: String, en: String, ar: String)] = [
        "#6366F1": ("indigo", "Indigo", "نيلي"),
        "#8B5CF6": ("purple", "Purple", "بنفسجي"),
        "#EC4899": ("pink", "Pink", "وردي"),
        "#EF4444": ("red", "Red", "أحمر"),
        "#F97316": ("orange", "Orange", "برتقالي"),
        "#EAB308": ("yellow", "Yellow", "أصفر"),
        "#22C55E": ("green", "Green", "أخضر"),
        "#06B6D4": ("cyan", "Cyan", "سماوي"),
        "#3B82F6": ("blue", "Blue", "أزرق"),
        "#84CC16": ("lime", "Lime", "ليموني"),
        "#F59E0B": ("amber", "Amber", "كهرماني"),
        "#10B981": ("emerald", "Emerald", "زمردي"),
    ]

    private func colorName(_ hex: String) -> String {
        guard let name = Self.colorNames[hex] else { return hex }
        return CollectionCategoryKind.tOpt(
            engine,
            "sheets:createPlaylist.colors.\(name.key)",
            language: language,
            en: name.en,
            ar: name.ar
        )
    }

    /// Exact 12 canonical playlist colors (`CreatePlaylistSheet.tsx:30-43`).
    private var colorGrid: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6),
            spacing: 10
        ) {
            ForEach(UserCollectionStore.playlistColorsHex, id: \.self) { hex in
                colorSwatch(hex)
            }
        }
    }

    private func colorSwatch(_ hex: String) -> some View {
        let isSelected = selectedColorHex.caseInsensitiveCompare(hex) == .orderedSame
        return Button {
            selectedColorHex = hex
        } label: {
            ZStack {
                Circle()
                    .fill(Color(bayaanHex: hex))
                    .frame(width: 32, height: 32)
                if isSelected {
                    Circle()
                        .strokeBorder(theme.text, lineWidth: 2.5)
                        .frame(width: 38, height: 38)
                }
            }
            .frame(width: 40, height: 40)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(colorName(hex))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("playlist_color_\(hex)")
    }

    public var body: some View {
        let previewColor = Color(bayaanHex: selectedColorHex)
        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            fixedHeightFraction: 0.62
        ) {
            VStack(spacing: 0) {
                // Header
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Text(
                            CollectionCategoryKind.tOpt(
                                engine,
                                "common:actions.cancel",
                                language: language,
                                en: "Cancel",
                                ar: "إلغاء"
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                    }
                    .frame(minWidth: BayaanScale.ms(60), alignment: .leading)

                    Spacer()

                    Text(
                        isEditMode
                            ? CollectionCategoryKind.tOpt(
                                engine,
                                "sheets:createPlaylist.editTitle",
                                language: language,
                                en: "Edit Playlist",
                                ar: "تعديل قائمة التشغيل"
                            )
                            : CollectionCategoryKind.tOpt(
                                engine,
                                "sheets:createPlaylist.title",
                                language: language,
                                en: "New Playlist",
                                ar: "قائمة تشغيل جديدة"
                            )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer()

                    Button {
                        guard canSave else { return }
                        onSave(trimmedName, selectedColorHex)
                        dismiss()
                    } label: {
                        Text(
                            CollectionCategoryKind.tOpt(
                                engine,
                                "common:actions.save",
                                language: language,
                                en: "Save",
                                ar: "حفظ"
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .opacity(canSave ? 1.0 : 0.4)
                    }
                    .disabled(!canSave)
                    .frame(minWidth: BayaanScale.ms(60), alignment: .trailing)
                    .accessibilityIdentifier("create_playlist_save_button")
                }
                .padding(.horizontal, BayaanScale.ms(20))
                .padding(.vertical, BayaanScale.ms(16))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(theme.text.opacity(0.06)).frame(height: 1)
                }

                ScrollView(showsIndicators: false) {
                    VStack(spacing: BayaanScale.ms(20)) {
                        // Hero Preview Card (`CreatePlaylistSheet.tsx:123-154`)
                        VStack(spacing: 0) {
                            ZStack {
                                Circle()
                                    .fill(previewColor.opacity(0.20))
                                    .frame(width: BayaanScale.ms(64), height: BayaanScale.ms(64))
                                    .shadow(color: previewColor.opacity(0.15), radius: 8, y: 4)
                                Circle()
                                    .fill(previewColor.opacity(0.15))
                                    .frame(width: BayaanScale.ms(56), height: BayaanScale.ms(56))
                                BayaanIconView(.playlist, size: BayaanScale.ms(30), color: previewColor)
                            }
                            .padding(.bottom, BayaanScale.ms(12))

                            Text(
                                trimmedName.isEmpty
                                    ? CollectionCategoryKind.tOpt(
                                        engine,
                                        "sheets:createPlaylist.previewName",
                                        language: language,
                                        en: "Your Playlist",
                                        ar: "قائمة التشغيل"
                                    )
                                    : trimmedName
                            )
                                .bayaanTextStyle(size: BayaanScale.ms(17), weight: .bold, language: language, tracking: -0.3)
                                .foregroundStyle(theme.text)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .frame(minHeight: BayaanScale.ms(22))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(BayaanScale.ms(20))
                        .background(
                            LinearGradient(
                                colors: [previewColor.opacity(0.20), previewColor.opacity(0.05)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                        )
                        .shadow(color: Color.black.opacity(0.08), radius: 8, y: 4)

                        // Name Input (maxLength 50 + live char count)
                        VStack(alignment: .leading, spacing: BayaanScale.ms(8)) {
                            HStack {
                                Text(
                                    CollectionCategoryKind.tOpt(
                                        engine,
                                        "sheets:createPlaylist.nameLabel",
                                        language: language,
                                        en: "Playlist Name",
                                        ar: "اسم قائمة التشغيل"
                                    )
                                )
                                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                                    .foregroundStyle(theme.textSecondary)
                                Spacer()
                                Text(charCountText)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                                    .foregroundStyle(charCountColor)
                            }

                            HStack(spacing: BayaanScale.ms(10)) {
                                Image(systemName: "pencil")
                                    .font(.system(size: BayaanScale.ms(14)))
                                    .foregroundStyle(theme.textSecondary)
                                TextField(
                                    CollectionCategoryKind.tOpt(
                                        engine,
                                        "sheets:createPlaylist.namePlaceholder",
                                        language: language,
                                        en: "e.g., Morning Recitations",
                                        ar: "مثال: تلاوات الصباح"
                                    ),
                                    text: $playlistName
                                )
                                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                                    .foregroundStyle(theme.text)
                                    .focused($nameFieldFocused)
                                    .autocorrectionDisabled(true)
                                    #if os(iOS)
                                    .textInputAutocapitalization(.never)
                                    #endif
                                    .onChange(of: playlistName) { oldValue, newValue in
                                        let clamped = UserCollectionStore.clampPlaylistName(newValue, after: oldValue)
                                        if clamped.unicodeScalars.count != newValue.unicodeScalars.count {
                                            playlistName = clamped
                                        }
                                    }
                                    .accessibilityIdentifier("create_playlist_name_field")
                            }
                            .padding(.horizontal, BayaanScale.ms(16))
                            .padding(.vertical, BayaanScale.ms(12))
                            .background(
                                theme.text.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                    .strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
                            )
                        }

                        colorGrid
                    }
                    .padding(.horizontal, BayaanScale.ms(20))
                    .padding(.top, BayaanScale.ms(16))
                    .padding(.bottom, BayaanScale.ms(36))
                }
            }
        }
        .onAppear {
            nameFieldFocused = true
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("create_playlist_sheet")
    }
}
