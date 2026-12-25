import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Shared Recitation Sheet Formatting Helpers (`recitationMarkRef.ts` 1:1)

private func recitationFootnoteText(
    engine: (any BayaanEngineProtocol)?,
    language: LanguageCode
) -> String {
    RecitationL10n.tr(
        "sheets:recitationSummary.footnote",
        engine: engine,
        language: language,
        en: "These are possible slips the phone heard. It does not check tajweed or harakat; a teacher does.",
        ar: "هذه مواضع محتملة سمعها الهاتف. لا يتحقق من التجويد أو الحركات، فذلك عند المعلّم."
    )
}

private func recitationSurahDisplayName(
    _ surah: UInt16,
    engine: (any BayaanEngineProtocol)?,
    language: LanguageCode
) -> String {
    RecitationL10n.surahDisplayName(surah, engine: engine, language: language)
}

private func recitationWordRefSubtitle(
    surah: UInt16,
    ayah: UInt16,
    wordPosition1Based: UInt16,
    isAdded: Bool,
    engine: (any BayaanEngineProtocol)?,
    language: LanguageCode
) -> String {
    let surahName = recitationSurahDisplayName(surah, engine: engine, language: language)
    let ayahStr = RecitationL10n.formatNumber(Int(ayah), engine: engine, language: language)
    let wordStr = RecitationL10n.formatNumber(Int(wordPosition1Based), engine: engine, language: language)
    let params = [
        TranslationParam(key: "surah", value: surahName),
        TranslationParam(key: "ayah", value: ayahStr),
        TranslationParam(key: "word", value: wordStr),
    ]
    if isAdded {
        return RecitationL10n.tr(
            "sheets:recitationSummary.addedRef",
            params: params,
            engine: engine,
            language: language,
            en: "{{surah}} · ayah {{ayah}} · before word {{word}}",
            ar: "{{surah}} · الآية {{ayah}} · قبل الكلمة {{word}}"
        )
    }
    return RecitationL10n.tr(
        "sheets:recitationSummary.wordRef",
        params: params,
        engine: engine,
        language: language,
        en: "{{surah}} · ayah {{ayah}} · word {{word}}",
        ar: "{{surah}} · الآية {{ayah}} · الكلمة {{word}}"
    )
}

private func recitationFlagRefSubtitle(
    _ flag: RecitationShownFlagModel,
    engine: (any BayaanEngineProtocol)?,
    language: LanguageCode
) -> String {
    RecitationL10n.tr(
        "sheets:recitationSummary.flagRef",
        params: [
            TranslationParam(key: "surah", value: recitationSurahDisplayName(flag.surah, engine: engine, language: language)),
            TranslationParam(key: "ayah", value: RecitationL10n.formatNumber(Int(flag.ayah), engine: engine, language: language)),
        ],
        engine: engine,
        language: language,
        en: "{{surah}} · ayah {{ayah}}",
        ar: "{{surah}} · الآية {{ayah}}"
    )
}

private func recitationHafsVerseText(
    verseKey: VerseKey,
    engine: (any BayaanEngineProtocol)?,
    studyService: (any MushafStudyDataSource)?
) -> String {
    if let text = try? engine?.verseArabicText(rewayah: .hafs, verseKey: verseKey), !text.isEmpty {
        return text
    }
    if let words = studyService?.getWbwWords(verseKey: verseKey, language: .en), !words.isEmpty {
        return words.map(\.textUthmani).joined(separator: " ")
    }
    if let words = engine?.wbwForVerse(verseKey: verseKey, language: .en), !words.isEmpty {
        return words.map(\.textUthmani).joined(separator: " ")
    }
    return ""
}

private func recitationHafsWordText(
    verseKey: VerseKey,
    wordPosition1Based: UInt16,
    fallback: String,
    engine: (any BayaanEngineProtocol)?,
    studyService: (any MushafStudyDataSource)?
) -> String {
    if !fallback.isEmpty { return fallback }
    let idx = Int(max(1, wordPosition1Based)) - 1
    let text = recitationHafsVerseText(verseKey: verseKey, engine: engine, studyService: studyService)
    let words = HifzWordText.words(of: verseKey, in: text)
    return words.indices.contains(idx) ? words[idx] : ""
}

// MARK: - Sheet 1: Recitation Setup / Intro (`RecitationIntroSheet.tsx` 1:1)

/// Sheet 1 of 5 (`recitation-intro`): explains Follow my recitation, 100% on-device privacy,
/// one-time offline Tilawa download, and Hafs scope before starting download/microphone.
public struct RecitationIntroSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    @Bindable public var controller: IosRecitationController
    public let engine: (any BayaanEngineProtocol)?
    public let onConfirmDownloadAndStart: () -> Void
    public let onNotNow: () -> Void

    @State private var showRemoveModelConfirm = false

    public init(
        controller: IosRecitationController,
        onConfirmDownloadAndStart: @escaping () -> Void,
        onNotNow: @escaping () -> Void = {},
        engine: (any BayaanEngineProtocol)? = nil
    ) {
        self.controller = controller
        self.engine = engine
        self.onConfirmDownloadAndStart = onConfirmDownloadAndStart
        self.onNotNow = onNotNow
    }

    private var resolvedEngine: (any BayaanEngineProtocol)? {
        engine ?? controller.appEngine
    }

    private struct IntroPoint: Identifiable {
        let id: String
        let glyph: BayaanSheetVectorGlyph
        let text: String
    }

    private var introPoints: [IntroPoint] {
        let eng = resolvedEngine
        let sizeStr = RecitationL10n.formatNumber(HifzModelArtifact.v1TotalDownloadMB, engine: eng, language: language)
        return [
            IntroPoint(
                id: "follows",
                glyph: .featherBookOpen,
                text: RecitationL10n.tr(
                    "sheets:recitationIntro.follows",
                    engine: eng,
                    language: language,
                    en: "Recite and the page follows you, ayah by ayah and word by word, turning pages as you go.",
                    ar: "اتلُ وتتابعك الصفحة آيةً آيةً وكلمةً كلمة، وتُقلَب الصفحات وأنت تتلو."
                )
            ),
            IntroPoint(
                id: "private",
                glyph: .featherLock,
                text: RecitationL10n.tr(
                    "sheets:recitationIntro.private",
                    engine: eng,
                    language: language,
                    en: "Recognition runs on your phone. Your voice is never uploaded, and it works offline.",
                    ar: "يعمل التعرّف على هاتفك. لا يُرفع صوتك أبدًا، ويعمل دون اتصال."
                )
            ),
            IntroPoint(
                id: "download",
                glyph: .featherDownload,
                text: RecitationL10n.tr(
                    "sheets:recitationIntro.download",
                    params: [TranslationParam(key: "size", value: sizeStr)],
                    engine: eng,
                    language: language,
                    en: "Needs the microphone and a one-time {{size}} MB download.",
                    ar: "يحتاج إلى الميكروفون وتنزيل لمرة واحدة بحجم {{size}} ميغابايت."
                )
            ),
            IntroPoint(
                id: "hafs",
                glyph: .featherInfo,
                text: RecitationL10n.tr(
                    "sheets:recitationIntro.hafs",
                    engine: eng,
                    language: language,
                    en: "Follows Hafs recitation. It finds your place; it does not check tajweed.",
                    ar: "يتابع التلاوة برواية حفص. يحدّد موضعك ولا يقيّم التجويد."
                )
            ),
        ]
    }

    public var body: some View {
        let palette = HifzStudioPalette.studio(isDark: theme.isDarkMode)
        let modelState = controller.modelManager.state
        let isReady = modelState.isV1BundleReady
        let eng = resolvedEngine

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            onDismiss: {
                onNotNow()
                dismiss()
            }
        ) {
            VStack(spacing: 0) {
                // Header (`RecitationIntroSheet.tsx:54-56,116-126`)
                Text(
                    RecitationL10n.tr(
                        "sheets:recitationIntro.title",
                        engine: eng,
                        language: language,
                        en: "Follow my recitation",
                        ar: "تابع تلاوتي"
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(palette.textPrimary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, BayaanScale.ms(16))
                    .padding(.bottom, BayaanScale.ms(16) + 1.5)
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(palette.textPrimary.opacity(0.06))
                            .frame(height: 1)
                    }

                ViewThatFits(in: .vertical) {
                    introContent(palette: palette, modelState: modelState, isReady: isReady)
                    ScrollView(showsIndicators: false) {
                        introContent(palette: palette, modelState: modelState, isReady: isReady)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .onDisappear { controller.cancelPendingAutoStart() }
        .alert(removeModelTitle, isPresented: $showRemoveModelConfirm) {
            removeModelActions
        } message: {
            Text(removeModelMessage)
        }
    }

    private func introContent(
        palette: HifzStudioPalette,
        modelState: ModelManagerState,
        isReady: Bool
    ) -> some View {
        let eng = resolvedEngine
        let pctStr = RecitationL10n.formatNumber(Int((modelState.overallFraction * 100).rounded()), engine: eng, language: language)
        return VStack(alignment: .leading, spacing: BayaanScale.ms(16)) {
            ForEach(introPoints) { point in
                HStack(alignment: .top, spacing: BayaanScale.ms(12)) {
                    BayaanSheetVectorIcon(
                        point.glyph,
                        size: BayaanScale.ms(18),
                        color: palette.textPrimary
                    )
                    .padding(.top, 1)

                    RecitationParagraphText(
                        text: point.text,
                        fontSize: BayaanScale.ms(14),
                        lineHeight: BayaanScale.ms(20),
                        color: palette.textSecondary,
                        language: language
                    )
                }
            }

            if let err = modelState.downloadErrorText(engine: eng, language: language) {
                Text(err)
                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                    .foregroundStyle(palette.red.foreground)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                if isReady {
                    dismiss()
                    onConfirmDownloadAndStart()
                } else {
                    onConfirmDownloadAndStart()
                }
            } label: {
                HStack(spacing: 8) {
                    if modelState.isDownloading {
                        ProgressView()
                            .tint(palette.ctaForeground)
                    }
                    Text(
                        modelState.isDownloading
                            ? RecitationL10n.tr(
                                "settings:mushafSettings.recitation.modelDownloading",
                                params: [TranslationParam(key: "percent", value: pctStr)],
                                engine: eng,
                                language: language,
                                en: "Downloading {{percent}}%",
                                ar: "جارٍ التنزيل {{percent}}٪"
                            )
                            : (isReady
                                ? (language == .ar ? "ابدأ التلاوة" : "Start reciting")
                                : RecitationL10n.tr(
                                    "sheets:recitationIntro.start",
                                    engine: eng,
                                    language: language,
                                    en: "Allow microphone and download",
                                    ar: "السماح بالميكروفون والتنزيل"
                                ))
                    )
                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                }
                .foregroundStyle(palette.ctaForeground)
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.ms(14))
                .background(
                    palette.ctaBackground,
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .disabled(modelState.isDownloading)
            .padding(.top, BayaanScale.ms(8))
            .accessibilityIdentifier("recitation_intro_start_button")

            if modelState.isDownloading {
                Button {
                    controller.cancelModelDownload()
                } label: {
                    Text(language == .ar ? "إلغاء التنزيل" : "Cancel download")
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, BayaanScale.ms(8))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("recitation_model_cancel_button")
            } else {
                Button {
                    onNotNow()
                    dismiss()
                } label: {
                    Text(
                        RecitationL10n.tr(
                            "sheets:recitationIntro.notNow",
                            engine: eng,
                            language: language,
                            en: "Not now",
                            ar: "ليس الآن"
                        )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, BayaanScale.ms(8))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("recitation_intro_not_now_button")
            }

            if modelState.installedBytes > 0 && !modelState.isDownloading {
                Button(role: .destructive) {
                    showRemoveModelConfirm = true
                } label: {
                    Text(
                        RecitationL10n.tr(
                            "settings:mushafSettings.recitation.removeModel",
                            engine: eng,
                            language: language,
                            en: "Remove recognition model",
                            ar: "إزالة نموذج التعرّف"
                        )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                        .foregroundStyle(palette.red.foreground)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, BayaanScale.ms(10))
                        .background(
                            palette.red.tint,
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("recitation_model_delete_button")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, BayaanScale.ms(20))
        .padding(.top, BayaanScale.ms(20))
        .padding(.bottom, BayaanScale.ms(40))
    }

    // Removing the model is confirmed first, as in `components/MushafSettingsContent.tsx::confirmRemove`.
    private var removeModelTitle: String {
        RecitationL10n.tr(
            "settings:mushafSettings.recitation.removeTitle",
            engine: resolvedEngine,
            language: language,
            en: "Remove recognition model?",
            ar: "إزالة نموذج التعرّف؟"
        )
    }

    private var removeModelMessage: String {
        let eng = resolvedEngine
        let size = RecitationL10n.formatNumber(HifzModelArtifact.v1TotalDownloadMB, engine: eng, language: language)
        return RecitationL10n.tr(
            "settings:mushafSettings.recitation.removeMessage",
            params: [TranslationParam(key: "size", value: size)],
            engine: eng,
            language: language,
            en: "Frees {{size}} MB. It downloads again the next time you tap the mic.",
            ar: "يحرّر {{size}} ميغابايت. يُنزَّل من جديد في المرة القادمة التي تضغط فيها على الميكروفون."
        )
    }

    @ViewBuilder
    private var removeModelActions: some View {
        let eng = resolvedEngine
        Button(
            RecitationL10n.tr("common:actions.cancel", engine: eng, language: language, en: "Cancel", ar: "إلغاء"),
            role: .cancel
        ) {}
        Button(
            RecitationL10n.tr("common:actions.remove", engine: eng, language: language, en: "Remove", ar: "إزالة"),
            role: .destructive
        ) {
            controller.deleteDownloadedModels()
        }
    }
}

// MARK: - Sheet 2: Recitation Mistake Sheet (`RecitationMistakeSheet.tsx` 1:1)

/// Sheet 2 of 5 (`recitation-mistake`): opened on single-tap of a marked recitation word (`markAtChar`).
/// Holds active recitation tracking while open, renders target word (except for `added`, which NEVER
/// displays non-Quran speech) + full Hafs ayah directly on sheet canvas, lets the user listen to the ayah,
/// dismiss ("I read it correctly"), or continue.
public struct RecitationMistakeSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let mark: RecitationMistakeSelection
    public let controller: IosRecitationController?
    public let engine: (any BayaanEngineProtocol)?
    public let studyService: (any MushafStudyDataSource)?
    public let onListenToAyah: (VerseKey) -> Void
    public let onDismissMark: ((RecitationMistakeSelection) -> Void)?

    @State private var heldTracking: Bool = false
    @State private var cachedFullAyah: String = ""
    @State private var cachedIsolatedWord: String = ""

    public init(
        mark: RecitationMistakeSelection,
        controller: IosRecitationController? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        studyService: (any MushafStudyDataSource)? = nil,
        onListenToAyah: @escaping (VerseKey) -> Void,
        onDismissMark: ((RecitationMistakeSelection) -> Void)? = nil
    ) {
        self.mark = mark
        self.controller = controller
        self.engine = engine
        self.studyService = studyService
        self.onListenToAyah = onListenToAyah
        self.onDismissMark = onDismissMark
    }

    private var resolvedEngine: (any BayaanEngineProtocol)? {
        engine ?? controller?.appEngine
    }

    private var headlineText: String {
        RecitationL10n.markKindMessage(
            kind: mark.kind,
            status: mark.status,
            engine: resolvedEngine,
            language: language
        )
    }

    public var body: some View {
        let palette = HifzStudioPalette.studio(isDark: theme.isDarkMode)
        let eng = resolvedEngine
        let subtitle = recitationWordRefSubtitle(
            surah: mark.surah,
            ayah: mark.ayah,
            wordPosition1Based: mark.wordPosition,
            isAdded: mark.isAddedMark,
            engine: eng,
            language: language
        )
        let fullAyah = cachedFullAyah
        let isolatedWord = mark.isAddedMark
            ? ""
            : (cachedIsolatedWord.isEmpty ? mark.arabicText : cachedIsolatedWord)

        BayaanActionSheetContainer(
            backgroundColor: palette.canvas,
            textColor: palette.textPrimary,
            showDragIndicator: true,
            showHairlineBorder: false
        ) {
            VStack(spacing: 0) {
                // Header (`RecitationMistakeSheet.tsx:114-117,259-277`)
                VStack(spacing: BayaanScale.ms(4)) {
                    Text(headlineText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(17), weight: .bold, language: language))
                        .foregroundStyle(palette.textPrimary)
                        .multilineTextAlignment(.center)
                    Text(subtitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.ms(14))
                .padding(.horizontal, BayaanScale.ms(20))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(palette.textPrimary.opacity(0.06))
                        .frame(height: 1)
                }

                ViewThatFits(in: .vertical) {
                    mistakeBody(palette: palette, isolatedWord: isolatedWord, fullAyah: fullAyah)
                    ScrollView(showsIndicators: false) {
                        mistakeBody(palette: palette, isolatedWord: isolatedWord, fullAyah: fullAyah)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .task(id: "\(mark.verseKey.keyString):\(mark.wordPosition):\(mark.isAddedMark)") {
            let vk = mark.verseKey
            let wordPos = mark.wordPosition
            let isAdded = mark.isAddedMark
            let fallback = mark.arabicText
            let engRef = resolvedEngine
            let dsRef = studyService
            let loaded: (String, String) = await Task.detached(priority: .userInitiated) {
                let ayah = recitationHafsVerseText(verseKey: vk, engine: engRef, studyService: dsRef)
                let word = isAdded
                    ? ""
                    : recitationHafsWordText(
                        verseKey: vk,
                        wordPosition1Based: wordPos,
                        fallback: fallback,
                        engine: engRef,
                        studyService: dsRef
                    )
                return (ayah, word)
            }.value
            if !Task.isCancelled {
                cachedFullAyah = loaded.0
                cachedIsolatedWord = loaded.1
            }
        }
        .onAppear {
            heldTracking = controller?.holdRecitationTracking() ?? false
        }
        .onDisappear {
            if heldTracking {
                heldTracking = false
                controller?.releaseRecitationTracking()
            }
        }
    }

    private func mistakeBody(
        palette: HifzStudioPalette,
        isolatedWord: String,
        fullAyah: String
    ) -> some View {
        let arabicStyle = StudyArabicStyle(engine: resolvedEngine)
        let wordSize = BayaanScale.ms(34)
        let ayahSize = BayaanScale.ms(19)
        return VStack(spacing: BayaanScale.ms(12)) {
            // Directly on sheet canvas — NO surface card wrapper (`RecitationMistakeSheet.tsx:204-242`).
            // For `.added`, NEVER displays heard non-Quran speech.
            VStack(spacing: BayaanScale.ms(8)) {
                if !mark.isAddedMark && !isolatedWord.isEmpty {
                    Text(isolatedWord)
                        .font(arabicStyle.font(size: wordSize, isMushafText: true))
                        .studyArabicWeight(arabicStyle.weight, size: wordSize)
                        .foregroundStyle(palette.textPrimary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .environment(\.layoutDirection, .rightToLeft)
                        .accessibilityIdentifier("recitation_mistake_target_word")
                }

                if !fullAyah.isEmpty {
                    Text(fullAyah)
                        .font(arabicStyle.font(size: ayahSize, isMushafText: true))
                        .studyArabicWeight(arabicStyle.weight, size: ayahSize)
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .environment(\.layoutDirection, .rightToLeft)
                        .accessibilityLabel(fullAyah)
                        .accessibilityIdentifier("recitation_mistake_ayah_text")
                }
            }
            .frame(maxWidth: .infinity)

            Button {
                heldTracking = false
                controller?.stopRecitation(reason: .superseded)
                dismiss()
                onListenToAyah(mark.verseKey)
            } label: {
                Text(
                    RecitationL10n.tr(
                        "sheets:recitationMistake.listen",
                        engine: resolvedEngine,
                        language: language,
                        en: "Listen to this ayah",
                        ar: "استمع إلى هذه الآية"
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                    .foregroundStyle(palette.ctaForeground)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, BayaanScale.ms(14))
                    .background(
                        palette.ctaBackground,
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("recitation_mistake_listen_button")

            Text(
                RecitationL10n.tr(
                    "sheets:recitationMistake.listenNote",
                    engine: resolvedEngine,
                    language: language,
                    en: "Listening ends this recitation. Tap the mic to start again.",
                    ar: "الاستماع يُنهي هذه التلاوة. اضغط على الميكروفون لتبدأ من جديد."
                )
            )
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)

            if mark.status == .mistake {
                Button {
                    if let onDismissMark {
                        onDismissMark(mark)
                    } else {
                        controller?.dismissRecitationMark(mark)
                    }
                    dismiss()
                } label: {
                    Text(
                        RecitationL10n.tr(
                            "sheets:recitationSummary.readCorrectly",
                            engine: resolvedEngine,
                            language: language,
                            en: "I read it correctly",
                            ar: "قرأتها صحيحة"
                        )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, BayaanScale.ms(10))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("recitation_mistake_dismiss_button")
            }

            Button {
                dismiss()
            } label: {
                Text(
                    RecitationL10n.tr(
                        "sheets:recitationMistake.continue",
                        engine: resolvedEngine,
                        language: language,
                        en: "Continue",
                        ar: "متابعة"
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, BayaanScale.ms(10))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("recitation_mistake_continue_button")

            Text(recitationFootnoteText(engine: resolvedEngine, language: language))
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                .foregroundStyle(palette.textSecondary)
                .lineSpacing(2)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, BayaanScale.ms(20))
        .padding(.top, BayaanScale.ms(16))
        .padding(.bottom, BayaanScale.ms(40))
    }
}

// MARK: - Sheet 3: Recitation Summary (`RecitationSummarySheet.tsx` 1:1)

/// Sheet 3 of 5 (`recitation-summary`): displays post-take range, word marks, and structural flags
/// with Show / Retry / "I read it correctly" (`RecitationSummarySheet.tsx`).
/// Supports opening in `.history` mode when launched directly from Settings / History.
public struct RecitationSummarySheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public enum SectionTab: String, CaseIterable, Identifiable {
        case currentTake = "Summary"
        case history = "History"
        public var id: String { rawValue }
    }

    @Bindable public var controller: IosRecitationController
    public let engine: (any BayaanEngineProtocol)?
    public let initialSummary: RecitationSummaryPayload?
    public let initialTab: SectionTab
    public let onShowVerse: (VerseKey) -> Void
    public let onRetryTarget: (PracticeTargetModel) -> Void

    @State private var selectedTab: SectionTab
    @State private var expandedTakeId: String? = nil
    @State private var expandedTakeRecord: RecitationTakeRecordModel? = nil
    @State private var confirmsClearHistory: Bool = false

    public init(
        controller: IosRecitationController,
        engine: (any BayaanEngineProtocol)? = nil,
        initialSummary: RecitationSummaryPayload? = nil,
        initialTab: SectionTab = .currentTake,
        onShowVerse: @escaping (VerseKey) -> Void,
        onRetryTarget: @escaping (PracticeTargetModel) -> Void
    ) {
        self.controller = controller
        self.engine = engine
        self.initialSummary = initialSummary
        self.initialTab = initialTab
        self.onShowVerse = onShowVerse
        self.onRetryTarget = onRetryTarget
        self._selectedTab = State(initialValue: initialTab)
    }

    private var resolvedEngine: (any BayaanEngineProtocol)? {
        engine ?? controller.appEngine
    }

    private var summary: RecitationSummaryPayload {
        controller.uiState.summaryPayload ?? initialSummary ?? RecitationSummaryPayload()
    }

    private var rangeSubtitle: String? {
        guard let first = summary.ayat.first, let last = summary.ayat.last else { return nil }
        let eng = resolvedEngine
        if first.surah != last.surah {
            let fromName = recitationSurahDisplayName(first.surah, engine: eng, language: language)
            let toName = recitationSurahDisplayName(last.surah, engine: eng, language: language)
            return RecitationL10n.tr(
                "sheets:recitationSummary.rangeSurahs",
                params: [
                    TranslationParam(key: "fromSurah", value: fromName),
                    TranslationParam(key: "from", value: RecitationL10n.formatNumber(Int(first.ayah), engine: eng, language: language)),
                    TranslationParam(key: "toSurah", value: toName),
                    TranslationParam(key: "to", value: RecitationL10n.formatNumber(Int(last.ayah), engine: eng, language: language)),
                ],
                engine: eng,
                language: language,
                en: "{{fromSurah}} {{from}} – {{toSurah}} {{to}}",
                ar: "{{fromSurah}} {{from}} – {{toSurah}} {{to}}"
            )
        } else if first.ayah == last.ayah {
            let name = recitationSurahDisplayName(first.surah, engine: eng, language: language)
            return RecitationL10n.tr(
                "sheets:recitationSummary.rangeOneAyah",
                params: [
                    TranslationParam(key: "surah", value: name),
                    TranslationParam(key: "ayah", value: RecitationL10n.formatNumber(Int(first.ayah), engine: eng, language: language)),
                ],
                engine: eng,
                language: language,
                en: "{{surah}} · ayah {{ayah}}",
                ar: "{{surah}} · الآية {{ayah}}"
            )
        } else {
            let name = recitationSurahDisplayName(first.surah, engine: eng, language: language)
            return RecitationL10n.tr(
                "sheets:recitationSummary.rangeOneSurah",
                params: [
                    TranslationParam(key: "surah", value: name),
                    TranslationParam(key: "from", value: RecitationL10n.formatNumber(Int(first.ayah), engine: eng, language: language)),
                    TranslationParam(key: "to", value: RecitationL10n.formatNumber(Int(last.ayah), engine: eng, language: language)),
                ],
                engine: eng,
                language: language,
                en: "{{surah}} · ayat {{from}}–{{to}}",
                ar: "{{surah}} · الآيات {{from}}–{{to}}"
            )
        }
    }

    public var body: some View {
        let palette = HifzStudioPalette.studio(isDark: theme.isDarkMode)
        let eng = resolvedEngine

        BayaanActionSheetContainer(
            backgroundColor: palette.canvas,
            textColor: palette.textPrimary,
            showDragIndicator: true,
            showHairlineBorder: false,
            onDismiss: {
                controller.dismissSummarySheet()
                dismiss()
            }
        ) {
            VStack(spacing: 0) {
                // Header (`RecitationSummarySheet.tsx:128-131,260-276`) with monochrome Summary / History switch
                VStack(spacing: BayaanScale.ms(10)) {
                    VStack(spacing: BayaanScale.ms(4)) {
                        Text(
                            selectedTab == .history
                                ? RecitationL10n.tr(
                                    "settings:mushafSettings.recitation.historyLabel",
                                    engine: eng,
                                    language: language,
                                    en: "Recitation history",
                                    ar: "سجل التلاوة"
                                )
                                : RecitationL10n.tr(
                                    "sheets:recitationSummary.title",
                                    engine: eng,
                                    language: language,
                                    en: "After your recitation",
                                    ar: "بعد تلاوتك"
                                )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                            .foregroundStyle(palette.textPrimary)
                            .multilineTextAlignment(.center)
                        if selectedTab == .currentTake, let rangeSubtitle {
                            Text(rangeSubtitle)
                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                                .foregroundStyle(palette.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                    }

                    HStack(spacing: 3) {
                        Button {
                            selectedTab = .currentTake
                        } label: {
                            Text(language == .ar ? "الملخص" : "Summary")
                                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                                .foregroundStyle(selectedTab == .currentTake ? palette.textPrimary : palette.textSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 32)
                                .background(
                                    selectedTab == .currentTake ? palette.canvas : Color.clear,
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
                                )
                                .shadow(
                                    color: selectedTab == .currentTake ? Color.black.opacity(0.08) : .clear,
                                    radius: 3,
                                    y: 1
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("recitation_summary_tab_take")

                        Button {
                            selectedTab = .history
                            controller.refreshRecitationHistory()
                        } label: {
                            let historyLabel: String = {
                                let base = language == .ar ? "السجل" : "History"
                                guard !controller.recentTakes.isEmpty else { return base }
                                let countStr = RecitationL10n.formatNumber(controller.recentTakes.count, engine: eng, language: language)
                                return "\(base) (\(countStr))"
                            }()
                            Text(historyLabel)
                                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                                .foregroundStyle(selectedTab == .history ? palette.textPrimary : palette.textSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 32)
                                .background(
                                    selectedTab == .history ? palette.canvas : Color.clear,
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
                                )
                                .shadow(
                                    color: selectedTab == .history ? Color.black.opacity(0.08) : .clear,
                                    radius: 3,
                                    y: 1
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("recitation_summary_tab_history")
                    }
                    .padding(3)
                    .background(
                        palette.textPrimary.opacity(0.04),
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                    )
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.ms(14))
                .padding(.horizontal, BayaanScale.ms(20))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(palette.textPrimary.opacity(0.06))
                        .frame(height: 1)
                }

                BayaanMaxHeightCapLayout(maxHeight: BayaanScale.ms(520)) {
                    ViewThatFits(in: .vertical) {
                        summaryScrollContent(palette: palette)
                        ScrollView(showsIndicators: false) {
                            summaryScrollContent(palette: palette)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            controller.refreshRecitationHistory()
        }
    }

    private func summaryScrollContent(palette: HifzStudioPalette) -> some View {
        let eng = resolvedEngine
        return VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
            if selectedTab == .currentTake {
                currentTakeBody(palette: palette)
            } else {
                historyBody(palette: palette)
            }

            Text(recitationFootnoteText(engine: eng, language: language))
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                .foregroundStyle(palette.textSecondary)
                .lineSpacing(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                controller.dismissSummarySheet()
                dismiss()
            } label: {
                Text(
                    RecitationL10n.tr(
                        "common:actions.done",
                        engine: eng,
                        language: language,
                        en: "Done",
                        ar: "تم"
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                    .foregroundStyle(palette.ctaForeground)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, BayaanScale.ms(14))
                    .background(
                        palette.ctaBackground,
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .padding(.top, BayaanScale.ms(4))
            .accessibilityIdentifier("recitation_summary_done_button")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, BayaanScale.ms(20))
        .padding(.top, BayaanScale.ms(16))
        .padding(.bottom, BayaanScale.ms(40))
    }

    @ViewBuilder
    private func currentTakeBody(palette: HifzStudioPalette) -> some View {
        let eng = resolvedEngine
        let showLabel = RecitationL10n.tr("sheets:recitationSummary.show", engine: eng, language: language, en: "Show", ar: "عرض")
        let retryLabel = RecitationL10n.tr("sheets:recitationSummary.retry", engine: eng, language: language, en: "Retry", ar: "أعد المحاولة")
        let readCorrectlyLabel = RecitationL10n.tr("sheets:recitationSummary.readCorrectly", engine: eng, language: language, en: "I read it correctly", ar: "قرأتها صحيحة")

        if summary.flags.isEmpty && summary.marks.isEmpty {
            Text(
                RecitationL10n.tr(
                    "sheets:recitationSummary.nothing",
                    engine: eng,
                    language: language,
                    en: "Nothing to check this time.",
                    ar: "لا شيء للمراجعة هذه المرة."
                )
            )
                .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.ms(8))
        }

        ForEach(summary.marks) { mark in
            let whereText = recitationWordRefSubtitle(
                surah: mark.surah,
                ayah: mark.ayah,
                wordPosition1Based: mark.wordPosition1Based,
                isAdded: mark.isAddedMark,
                engine: eng,
                language: language
            )
            VStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
                Text(whereText)
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                    .foregroundStyle(palette.textPrimary)
                    .multilineTextAlignment(.leading)
                Text(
                    RecitationL10n.markKindMessage(
                        kind: mark.kind,
                        status: mark.status,
                        engine: eng,
                        language: language
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.leading)
                HStack(spacing: BayaanScale.ms(8)) {
                    actionChip(showLabel, place: whereText, palette: palette) {
                        controller.dismissSummarySheet()
                        dismiss()
                        onShowVerse(VerseKey(surah: mark.surah, ayah: mark.ayah))
                    }
                    .accessibilityIdentifier("recitation_summary_show_button")

                    actionChip(retryLabel, place: whereText, palette: palette) {
                        controller.dismissSummarySheet()
                        dismiss()
                        onRetryTarget(.singleAyah(VerseKey(surah: mark.surah, ayah: mark.ayah), mode: .correction))
                    }
                    .accessibilityIdentifier("recitation_summary_retry_button")

                    if mark.status == .mistake {
                        actionChip(readCorrectlyLabel, place: whereText, palette: palette) {
                            controller.dismissSummaryMark(mark)
                        }
                    }
                }
                .padding(.top, BayaanScale.ms(6))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(BayaanScale.ms(12))
            .background(
                palette.textPrimary.opacity(0.04),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
            )
        }

        if !summary.flags.isEmpty {
            let worthChecking = RecitationL10n.tr(
                "sheets:recitationSummary.worthChecking",
                engine: eng,
                language: language,
                en: "Worth checking",
                ar: "تستحق المراجعة"
            )
            Text(language.isRTL ? worthChecking : worthChecking.uppercased())
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                .foregroundStyle(palette.textSecondary.opacity(0.70))

            ForEach(summary.flags) { flag in
                let whereText = recitationFlagRefSubtitle(flag, engine: eng, language: language)
                VStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
                    Text(whereText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                        .foregroundStyle(palette.textPrimary)
                        .multilineTextAlignment(.leading)
                    Text(RecitationL10n.shownFlagMessage(flag.parsedKind, engine: eng, language: language))
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: BayaanScale.ms(8)) {
                        actionChip(showLabel, place: whereText, palette: palette) {
                            controller.dismissSummarySheet()
                            dismiss()
                            onShowVerse(VerseKey(surah: flag.surah, ayah: flag.ayah))
                        }
                        actionChip(retryLabel, place: whereText, palette: palette) {
                            controller.dismissSummarySheet()
                            dismiss()
                            onRetryTarget(.singleAyah(VerseKey(surah: flag.surah, ayah: flag.ayah), mode: .correction))
                        }
                        actionChip(readCorrectlyLabel, place: whereText, palette: palette) {
                            controller.dismissShownFlag(flag)
                        }
                    }
                    .padding(.top, BayaanScale.ms(6))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(BayaanScale.ms(12))
                .background(
                    palette.textPrimary.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                )
            }
        }
    }

    @ViewBuilder
    private func historyBody(palette: HifzStudioPalette) -> some View {
        let eng = resolvedEngine
        if controller.recentTakes.isEmpty {
            Text(language == .ar ? "لا يوجد سجل تلاوة بعد." : "No recitation history yet.")
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                .foregroundStyle(palette.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.ms(16))
        } else {
            HStack {
                Text(language == .ar ? "الجلسات" : "Takes")
                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                Text(RecitationL10n.formatNumber(controller.recentTakes.count, engine: eng, language: language))
                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                    .foregroundStyle(palette.textPrimary)
            }
            .padding(.horizontal, BayaanScale.ms(4))

            ForEach(controller.recentTakes) { take in
                VStack(alignment: .leading, spacing: BayaanScale.ms(8)) {
                    Button {
                        if expandedTakeId == take.id {
                            expandedTakeId = nil
                            expandedTakeRecord = nil
                        } else {
                            expandedTakeId = take.id
                            expandedTakeRecord = controller.loadTakeDetails(takeId: take.id)
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(localizedPurpose(take.purpose)) · \(localizedAyatCount(Int(take.ayatCount)))")
                                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                                    .foregroundStyle(palette.textPrimary)
                                    .multilineTextAlignment(.leading)
                                Text(formatTakeTimestamp(take.startedAtMs))
                                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Spacer()
                            if take.flagCount > 0 {
                                Text(localizedFlagCount(Int(take.flagCount)))
                                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                                    .foregroundStyle(palette.red.foreground)
                            }
                            Image(systemName: expandedTakeId == take.id ? "chevron.up" : "chevron.down")
                                .font(.system(size: BayaanScale.ms(12), weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    .buttonStyle(.plain)

                    if expandedTakeId == take.id, let record = expandedTakeRecord {
                        Rectangle()
                            .fill(palette.textPrimary.opacity(0.06))
                            .frame(height: 1)
                        let flags = RecitationShownFlagModel.saved(record.flags, dismissed: controller.dismissedFlagKeys)
                        ForEach(flags) { flag in
                            historyFlagRow(flag, palette: palette)
                        }
                        let mistakeWords = record.words.filter { $0.result == .mistake }
                        if flags.isEmpty && mistakeWords.isEmpty {
                            Text(language == .ar ? "لا توجد علامات كلمات متبقية في هذه الجلسة." : "No remaining word marks in this take.")
                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                                .foregroundStyle(palette.textSecondary)
                                .multilineTextAlignment(.leading)
                        } else {
                            ForEach(mistakeWords) { w in
                                let whereText = recitationWordRefSubtitle(
                                    surah: w.surah,
                                    ayah: w.ayah,
                                    wordPosition1Based: w.word,
                                    isAdded: w.added,
                                    engine: eng,
                                    language: language
                                )
                                let dismissLabel = language == .ar ? "تجاهل" : "Dismiss"
                                HStack {
                                    Text(whereText)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                                    .foregroundStyle(palette.textPrimary)
                                    .multilineTextAlignment(.leading)
                                    Spacer()
                                    Button(dismissLabel) {
                                        controller.dismissRecitationMark(
                                            RecitationMistakeSelection(
                                                surah: w.surah,
                                                ayah: w.ayah,
                                                wordPosition: w.word,
                                                arabicText: "",
                                                kind: w.kind ?? (w.added ? .added : .wrong),
                                                takeId: record.id
                                            )
                                        )
                                        expandedTakeRecord = controller.loadTakeDetails(takeId: take.id)
                                    }
                                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                                    .foregroundStyle(palette.textSecondary)
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("\(dismissLabel), \(whereText)")
                                }
                            }
                        }
                    }
                }
                .padding(BayaanScale.ms(12))
                .background(
                    palette.textPrimary.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                )
            }

            Button(role: .destructive) {
                confirmsClearHistory = true
            } label: {
                Text(language == .ar ? "مسح السجل" : "Clear history")
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                    .foregroundStyle(palette.red.foreground)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, BayaanScale.ms(10))
                    .background(
                        palette.red.tint,
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("recitation_summary_clear_history_button")
            .alert(clearHistoryText("settings:mushafSettings.recitation.historyConfirmTitle",
                                    en: "Clear recitation history?", ar: "مسح سجل التلاوة؟"),
                   isPresented: $confirmsClearHistory) {
                clearHistoryButtons
            } message: {
                Text(clearHistoryText(
                    "settings:mushafSettings.recitation.historyConfirmMessage",
                    en: "Deletes the ayat, peeks and pauses saved from your recitations on this phone.",
                    ar: "يحذف من هذا الهاتف ما حُفظ من تلاواتك: الآيات وما كشفته منها ومواضع توقفك."
                ))
            }
        }
    }

    private func historyFlagRow(_ flag: RecitationShownFlagModel, palette: HifzStudioPalette) -> some View {
        let eng = resolvedEngine
        return VStack(alignment: .leading, spacing: 2) {
            Text(recitationFlagRefSubtitle(flag, engine: eng, language: language))
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.leading)
            Text(RecitationL10n.shownFlagMessage(flag.parsedKind, engine: eng, language: language))
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func clearHistoryText(_ key: String, en: String, ar: String) -> String {
        RecitationL10n.tr(key, engine: resolvedEngine, language: language, en: en, ar: ar)
    }

    @ViewBuilder
    private var clearHistoryButtons: some View {
        Button(clearHistoryText("common:actions.cancel", en: "Cancel", ar: "إلغاء"), role: .cancel) {}
        Button(clearHistoryText("common:actions.clear", en: "Clear", ar: "مسح"), role: .destructive) {
            controller.clearRecitationHistory()
            expandedTakeId = nil
            expandedTakeRecord = nil
        }
    }

    private func localizedPurpose(_ purpose: RecitationPurposeKind) -> String {
        switch purpose {
        case .follow: return language == .ar ? "متابعة" : "Follow"
        case .identify: return language == .ar ? "تعرّف" : "Identify"
        case .practice: return language == .ar ? "تدريب" : "Practice"
        }
    }

    private func localizedAyatCount(_ count: Int) -> String {
        let eng = resolvedEngine
        if let eng, eng.currentLanguage() == language {
            let val = eng.translatePlural(key: "common:counts.ayahs", count: Int64(count), params: [])
            if !val.isEmpty && val != "common:counts.ayahs" {
                return val
            }
        }
        let num = RecitationL10n.formatNumber(count, engine: eng, language: language)
        if language == .ar {
            switch count {
            case 0: return "لا توجد آيات"
            case 1: return "آية واحدة"
            case 2: return "آيتان"
            case 3...10: return "\(num) آيات"
            default: return "\(num) آية"
            }
        }
        return "\(count) ayat"
    }

    private func localizedFlagCount(_ count: Int) -> String {
        let num = RecitationL10n.formatNumber(count, engine: resolvedEngine, language: language)
        if language == .ar {
            switch count {
            case 1: return "ملاحظة واحدة"
            case 2: return "ملاحظتان"
            case 3...10: return "\(num) ملاحظات"
            default: return "\(num) ملاحظة"
            }
        }
        return "\(count) flag(s)"
    }

    /// `place` names the row for VoiceOver, as every row has the same buttons.
    private func actionChip(
        _ label: String,
        place: String,
        palette: HifzStudioPalette,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(label)
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                .foregroundStyle(palette.textPrimary)
                .padding(.horizontal, BayaanScale.ms(12))
                .padding(.vertical, BayaanScale.ms(10))
                .background(
                    palette.textPrimary.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label), \(place)")
    }

    private func formatTakeTimestamp(_ unixMs: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(unixMs) / 1000.0)
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        formatter.locale = Locale(identifier: language.rawValue)
        return formatter.string(from: date)
    }
}

// MARK: - Sheet 4: Ayah Practice Sheet (`RecitationPracticeSheet.tsx` 1:1)

/// Sheet 4 of 5 (`recitation-practice`): targeted retry take from memory with peek toggle,
/// structural & word correction flags, retry loop, and `RecitationLog` v4 logging.
public struct RecitationPracticeSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    @Bindable public var controller: IosRecitationController
    public let target: PracticeTargetModel
    public let engine: (any BayaanEngineProtocol)?
    public let studyService: (any MushafStudyDataSource)?
    public let autoStart: Bool

    public enum InitialSheetAction: Equatable, Sendable {
        case autoStartListening
        case promptDownloadModel
        case readyToStartManually
    }

    public nonisolated static func resolveInitialAction(
        autoStart: Bool,
        isV1BundleReady: Bool
    ) -> InitialSheetAction {
        guard isV1BundleReady else { return .promptDownloadModel }
        return autoStart ? .autoStartListening : .readyToStartManually
    }

    @State private var peeking: Bool = false
    @State private var askDownloadFirst: Bool = false
    @State private var cachedFirstAyahText: String = ""

    public init(
        controller: IosRecitationController,
        target: PracticeTargetModel,
        engine: (any BayaanEngineProtocol)? = nil,
        studyService: (any MushafStudyDataSource)? = nil,
        autoStart: Bool = true
    ) {
        self.controller = controller
        self.target = target
        self.engine = engine
        self.studyService = studyService
        self.autoStart = autoStart
    }

    private var resolvedEngine: (any BayaanEngineProtocol)? {
        engine ?? controller.appEngine
    }

    private var targetSubtitle: String {
        guard let s = target.fromSurah, let a = target.fromAyah else { return "" }
        let eng = resolvedEngine
        let name = recitationSurahDisplayName(s, engine: eng, language: language)
        let endAyah = target.toAyah ?? a
        if endAyah == a {
            return RecitationL10n.tr(
                "sheets:recitationSummary.rangeOneAyah",
                params: [
                    TranslationParam(key: "surah", value: name),
                    TranslationParam(key: "ayah", value: RecitationL10n.formatNumber(Int(a), engine: eng, language: language)),
                ],
                engine: eng,
                language: language,
                en: "{{surah}} · ayah {{ayah}}",
                ar: "{{surah}} · الآية {{ayah}}"
            )
        }
        return RecitationL10n.tr(
            "sheets:recitationSummary.rangeOneSurah",
            params: [
                TranslationParam(key: "surah", value: name),
                TranslationParam(key: "from", value: RecitationL10n.formatNumber(Int(a), engine: eng, language: language)),
                TranslationParam(key: "to", value: RecitationL10n.formatNumber(Int(endAyah), engine: eng, language: language)),
            ],
            engine: eng,
            language: language,
            en: "{{surah}} · ayat {{from}}–{{to}}",
            ar: "{{surah}} · الآيات {{from}}–{{to}}"
        )
    }

    public var body: some View {
        let palette = HifzStudioPalette.studio(isDark: theme.isDarkMode)
        let state = controller.practiceState
        let eng = resolvedEngine
        let firstAyahText = cachedFirstAyahText

        BayaanActionSheetContainer(
            backgroundColor: palette.canvas,
            textColor: palette.textPrimary,
            showDragIndicator: true,
            showHairlineBorder: false,
            onDismiss: {
                controller.stopPractice()
                dismiss()
            }
        ) {
            VStack(spacing: 0) {
                // Header (`RecitationPracticeSheet.tsx:114-117,274-290`)
                VStack(spacing: BayaanScale.ms(4)) {
                    Text(
                        RecitationL10n.tr(
                            "sheets:practice.title",
                            engine: eng,
                            language: language,
                            en: "Practice",
                            ar: "تدريب"
                        )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                        .foregroundStyle(palette.textPrimary)
                        .multilineTextAlignment(.center)
                    if !targetSubtitle.isEmpty {
                        let attemptNum = RecitationL10n.formatNumber(Int(state.attempt), engine: eng, language: language)
                        let attemptSuffix = language == .ar ? " · المحاولة \(attemptNum)" : " · Attempt \(attemptNum)"
                        Text(state.attempt > 1 ? "\(targetSubtitle)\(attemptSuffix)" : targetSubtitle)
                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                            .foregroundStyle(palette.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.ms(14))
                .padding(.horizontal, BayaanScale.ms(20))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(palette.textPrimary.opacity(0.06))
                        .frame(height: 1)
                }

                ViewThatFits(in: .vertical) {
                    practiceBody(palette: palette, state: state, firstAyahText: firstAyahText)
                    ScrollView(showsIndicators: false) {
                        practiceBody(palette: palette, state: state, firstAyahText: firstAyahText)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .task(id: target.firstExpectedVerse?.keyString ?? "") {
            guard let vk = target.firstExpectedVerse else {
                cachedFirstAyahText = ""
                return
            }
            let engRef = resolvedEngine
            let dsRef = studyService
            let text = await Task.detached(priority: .userInitiated) {
                recitationHafsVerseText(verseKey: vk, engine: engRef, studyService: dsRef)
            }.value
            if !Task.isCancelled {
                cachedFirstAyahText = text
            }
        }
        .onAppear {
            controller.resetPracticeState()
            let isReady = controller.modelManager.refresh().isV1BundleReady
            let action = Self.resolveInitialAction(autoStart: autoStart, isV1BundleReady: isReady)
            switch action {
            case .autoStartListening:
                askDownloadFirst = false
                controller.startPractice(target: target)
            case .promptDownloadModel:
                askDownloadFirst = true
            case .readyToStartManually:
                askDownloadFirst = false
            }
        }
        .onDisappear {
            controller.stopPractice()
        }
    }

    private func practiceBody(
        palette: HifzStudioPalette,
        state: PracticeUiState,
        firstAyahText: String
    ) -> some View {
        let eng = resolvedEngine
        let arabicStyle = StudyArabicStyle(engine: eng)
        let ayahSize = BayaanScale.ms(20)
        return VStack(spacing: BayaanScale.ms(12)) {
            Text(
                RecitationL10n.tr(
                    "sheets:practice.reciteFromMemory",
                    engine: eng,
                    language: language,
                    en: "Recite from memory",
                    ar: "اتلُ من حفظك"
                )
            )
                .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)

            Button {
                peeking.toggle()
            } label: {
                Text(
                    peeking
                        ? RecitationL10n.tr("sheets:practice.hideAyah", engine: eng, language: language, en: "Hide the ayah", ar: "أخفِ الآية")
                        : RecitationL10n.tr("sheets:practice.showAyah", engine: eng, language: language, en: "Show the ayah", ar: "أظهر الآية")
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                    .foregroundStyle(palette.textSecondary)
                    .padding(.vertical, BayaanScale.ms(10))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("recitation_practice_peek_button")

            // Peeked ayah directly on sheet canvas — NO surface card (`RecitationPracticeSheet.tsx:216-231,303-305`)
            if peeking && !firstAyahText.isEmpty {
                ViewThatFits(in: .vertical) {
                    Text(firstAyahText)
                        .font(arabicStyle.font(size: ayahSize, isMushafText: true))
                        .studyArabicWeight(arabicStyle.weight, size: ayahSize)
                        .foregroundStyle(palette.textPrimary)
                        .multilineTextAlignment(.center)
                        .environment(\.layoutDirection, .rightToLeft)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("recitation_practice_ayah_text")

                    ScrollView(showsIndicators: true) {
                        Text(firstAyahText)
                            .font(arabicStyle.font(size: ayahSize, isMushafText: true))
                            .studyArabicWeight(arabicStyle.weight, size: ayahSize)
                            .foregroundStyle(palette.textPrimary)
                            .multilineTextAlignment(.center)
                            .environment(\.layoutDirection, .rightToLeft)
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("recitation_practice_ayah_text")
                    }
                    .frame(maxHeight: BayaanScale.ms(240))
                }
            }

            practiceStatusBody(state: state, palette: palette)

            Text(recitationFootnoteText(engine: eng, language: language))
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                .foregroundStyle(palette.textSecondary)
                .lineSpacing(2)
                .multilineTextAlignment(.center)

            Button {
                controller.stopPractice()
                dismiss()
            } label: {
                Text(
                    RecitationL10n.tr(
                        "common:actions.done",
                        engine: eng,
                        language: language,
                        en: "Done",
                        ar: "تم"
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, BayaanScale.ms(10))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("recitation_practice_done_button")
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, BayaanScale.ms(20))
        .padding(.top, BayaanScale.ms(16))
        .padding(.bottom, BayaanScale.ms(40))
    }

    @ViewBuilder
    private func practiceStatusBody(state: PracticeUiState, palette: HifzStudioPalette) -> some View {
        let eng = resolvedEngine
        let tryAgainLabel = RecitationL10n.tr("common:actions.tryAgain", engine: eng, language: language, en: "Try again", ar: "حاول مجددًا")
        switch state.status {
        case .done:
            if let verdict = state.verdict {
                VStack(spacing: BayaanScale.ms(12)) {
                    Text(RecitationL10n.practiceOutcomeMessage(verdict.outcome, engine: eng, language: language))
                        .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                        .foregroundStyle(palette.textPrimary)
                        .multilineTextAlignment(.center)

                    ForEach(verdict.flags) { flag in
                        let ref = RecitationL10n.tr(
                            "sheets:recitationSummary.flagRef",
                            params: [
                                TranslationParam(key: "surah", value: recitationSurahDisplayName(flag.surah, engine: eng, language: language)),
                                TranslationParam(key: "ayah", value: RecitationL10n.formatNumber(Int(flag.ayah), engine: eng, language: language)),
                            ],
                            engine: eng,
                            language: language,
                            en: "{{surah}} · ayah {{ayah}}",
                            ar: "{{surah}} · الآية {{ayah}}"
                        )
                        let msg = RecitationL10n.shownFlagMessage(
                            RecitationShownFlagKind(rawValue: flag.shownKind),
                            engine: eng,
                            language: language
                        )
                        Text(
                            RecitationL10n.tr(
                                "sheets:practice.flagLine",
                                params: [
                                    TranslationParam(key: "ref", value: ref),
                                    TranslationParam(key: "message", value: msg),
                                ],
                                engine: eng,
                                language: language,
                                en: "{{ref}}: {{message}}",
                                ar: "{{ref}}: {{message}}"
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                            .foregroundStyle(palette.textSecondary)
                            .multilineTextAlignment(.center)
                    }

                    Button {
                        controller.retryPractice()
                    } label: {
                        Text(tryAgainLabel)
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                            .foregroundStyle(palette.ctaForeground)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, BayaanScale.ms(14))
                            .background(
                                palette.ctaBackground,
                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("recitation_practice_try_again_button")
                }
            }

        case .error:
            VStack(spacing: BayaanScale.ms(12)) {
                Text(RecitationL10n.identifyErrorMessage(state.errorCode ?? .other, engine: eng, language: language))
                    .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                    .foregroundStyle(palette.textPrimary)
                    .multilineTextAlignment(.center)

                if state.errorCode == .permission {
                    Button {
                        openAppSettings()
                    } label: {
                        Text(
                            RecitationL10n.tr(
                                "sheets:whichAyah.openSettings",
                                engine: eng,
                                language: language,
                                en: "Open Settings",
                                ar: "فتح الإعدادات"
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                            .foregroundStyle(palette.ctaForeground)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, BayaanScale.ms(14))
                            .background(
                                palette.ctaBackground,
                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        controller.startPractice(target: target)
                    } label: {
                        Text(tryAgainLabel)
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                            .foregroundStyle(palette.ctaForeground)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, BayaanScale.ms(14))
                            .background(
                                palette.ctaBackground,
                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("recitation_practice_try_again_button")
                }
            }

        case .idle:
            if askDownloadFirst || !controller.modelManager.state.isV1BundleReady {
                let sizeStr = RecitationL10n.formatNumber(HifzModelArtifact.v1TotalDownloadMB, engine: eng, language: language)
                let downloadSentence = RecitationL10n.tr(
                    "sheets:recitationIntro.download",
                    params: [TranslationParam(key: "size", value: sizeStr)],
                    engine: eng,
                    language: language,
                    en: "Needs the microphone and a one-time {{size}} MB download.",
                    ar: "يحتاج إلى الميكروفون وتنزيل لمرة واحدة بحجم {{size}} ميغابايت."
                )
                let privateSentence = RecitationL10n.tr(
                    "sheets:recitationIntro.private",
                    engine: eng,
                    language: language,
                    en: "Recognition runs on your phone.",
                    ar: "يعمل التعرّف على هاتفك. لا يُرفع صوتك أبدًا، ويعمل دون اتصال."
                )
                VStack(spacing: BayaanScale.ms(12)) {
                    Text(language == .ar ? "نموذج التعرّف دون اتصال مطلوب" : "Offline recognition model required")
                        .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                        .foregroundStyle(palette.textPrimary)
                        .multilineTextAlignment(.center)

                    Text("\(downloadSentence) \(privateSentence)")
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.center)

                    Button {
                        askDownloadFirst = false
                        controller.startPractice(target: target)
                    } label: {
                        Text(
                            RecitationL10n.tr(
                                "sheets:recitationIntro.start",
                                engine: eng,
                                language: language,
                                en: "Allow microphone and download",
                                ar: "السماح بالميكروفون والتنزيل"
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                            .foregroundStyle(palette.ctaForeground)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, BayaanScale.ms(14))
                            .background(
                                palette.ctaBackground,
                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("recitation_practice_download_button")
                }
                .padding(.vertical, BayaanScale.ms(6))
            } else {
                Button {
                    controller.startPractice(target: target)
                } label: {
                    Text(language == .ar ? "ابدأ التدريب" : "Start practice")
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                        .foregroundStyle(palette.ctaForeground)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, BayaanScale.ms(14))
                        .background(
                            palette.ctaBackground,
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("recitation_practice_start_button")
            }

        case .downloading, .loading, .listening, .paused:
            let downloadFraction = max(state.downloadProgress, controller.modelManager.state.overallFraction)
            let pctStr = RecitationL10n.formatNumber(Int((downloadFraction * 100).rounded()), engine: eng, language: language)
            VStack(spacing: BayaanScale.ms(10)) {
                ProgressView()
                    .tint(palette.textPrimary)
                Text(
                    state.status == .downloading
                        ? RecitationL10n.tr(
                            "sheets:whichAyah.downloading",
                            params: [TranslationParam(key: "percent", value: pctStr)],
                            engine: eng,
                            language: language,
                            en: "Downloading the recognition model… {{percent}}%",
                            ar: "جارٍ تنزيل نموذج التعرّف… {{percent}}٪"
                        )
                        : state.status == .paused
                            ? RecitationL10n.tr("sheets:whichAyah.paused", engine: eng, language: language, en: "Paused until the call or audio ends…", ar: "متوقف مؤقتًا حتى ينتهي الاتصال أو الصوت…")
                            : state.status == .listening
                                ? RecitationL10n.tr("sheets:whichAyah.listening", engine: eng, language: language, en: "Listening…", ar: "جارٍ الاستماع…")
                                : RecitationL10n.tr("sheets:whichAyah.loading", engine: eng, language: language, en: "Getting ready…", ar: "جارٍ التجهيز…")
                )
                .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)

                if state.status == .listening {
                    Button {
                        controller.stopPractice(reason: .user)
                    } label: {
                        Text(language == .ar ? "إنهاء والمراجعة" : "Finish and check")
                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                            .foregroundStyle(palette.textPrimary)
                            .padding(.horizontal, BayaanScale.ms(16))
                            .padding(.vertical, BayaanScale.ms(10))
                            .background(palette.textPrimary.opacity(0.06), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("recitation_practice_stop_button")
                }
            }
            .padding(.vertical, BayaanScale.ms(12))
        }
    }
}

// MARK: - Sheet 5: Which Ayah? Voice Identification Sheet (`WhichAyahSheet.tsx` 1:1 + Native Polish)

/// Wrapping centered flow layout for identical-ayah ("twins") chips so chips wrap gracefully
/// onto multiple rows on compact phones and in Arabic RTL without clipping or horizontal compression.
private struct WhichAyahFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 8

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rows: [[CGSize]] = [[]]
        var currentRowWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].isEmpty ? size.width : currentRowWidth + horizontalSpacing + size.width
            if needed > maxWidth, !rows[rows.count - 1].isEmpty {
                rows.append([size])
                currentRowWidth = size.width
            } else {
                rows[rows.count - 1].append(size)
                currentRowWidth = needed
            }
        }

        let totalHeight = rows.enumerated().reduce(CGFloat(0)) { acc, item in
            let rowHeight = item.element.map(\.height).max() ?? 0
            return acc + rowHeight + (item.offset > 0 ? verticalSpacing : 0)
        }
        let maxRowWidth = rows.map { row in
            row.reduce(CGFloat(0)) { $0 + $1.width } + CGFloat(max(0, row.count - 1)) * horizontalSpacing
        }.max() ?? 0

        return CGSize(
            width: proposal.width ?? maxRowWidth,
            height: totalHeight
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        var rows: [[(LayoutSubview, CGSize)]] = [[]]
        var currentRowWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].isEmpty ? size.width : currentRowWidth + horizontalSpacing + size.width
            if needed > bounds.width, !rows[rows.count - 1].isEmpty {
                rows.append([(subview, size)])
                currentRowWidth = size.width
            } else {
                rows[rows.count - 1].append((subview, size))
                currentRowWidth = needed
            }
        }

        var y = bounds.minY
        for row in rows {
            let rowWidth = row.reduce(CGFloat(0)) { $0 + $1.1.width }
                + CGFloat(max(0, row.count - 1)) * horizontalSpacing
            let rowHeight = row.map { $0.1.height }.max() ?? 0
            var x = bounds.minX + max(0, (bounds.width - rowWidth) * 0.5)
            for (subview, size) in row {
                subview.place(
                    at: CGPoint(x: x, y: y + (rowHeight - size.height) * 0.5),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: size.width, height: size.height)
                )
                x += size.width + horizontalSpacing
            }
            y += rowHeight + verticalSpacing
        }
    }
}

/// Sheet 5 of 5 (`which-ayah`): listens offline for Hafs recitation, surfaces ranked
/// `verse_candidate` / `word_progress` + `identicalAyatOf` twins chips (max 3 + "+N"),
/// continues following after first match, and gates `"Play from here"` strictly to Hafs Mushaf.
public struct WhichAyahSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let maxTwinChips = 3

    @Bindable public var controller: IosRecitationController
    public let engine: (any BayaanEngineProtocol)?
    public let studyService: (any MushafStudyDataSource)?
    public let isHafsMushaf: Bool
    public let onOpenInMushaf: (_ verseKey: VerseKey, _ playFromHere: Bool) -> Void

    @State private var askDownloadFirst: Bool? = nil
    @State private var pulseActive: Bool = false
    @State private var cachedFoundVerseKey: VerseKey? = nil
    @State private var cachedFoundVerseText: String = ""

    public init(
        controller: IosRecitationController,
        engine: (any BayaanEngineProtocol)? = nil,
        studyService: (any MushafStudyDataSource)? = nil,
        isHafsMushaf: Bool = true,
        onOpenInMushaf: @escaping (_ verseKey: VerseKey, _ playFromHere: Bool) -> Void
    ) {
        self.controller = controller
        self.engine = engine
        self.studyService = studyService
        self.isHafsMushaf = isHafsMushaf
        self.onOpenInMushaf = onOpenInMushaf
    }

    private var resolvedEngine: (any BayaanEngineProtocol)? {
        engine ?? controller.appEngine
    }

    private var ctaBackground: Color {
        theme.text
    }

    private var ctaForeground: Color {
        theme.background
    }

    private var subtleSurface: Color {
        theme.text.opacity(theme.isDarkMode ? 0.06 : 0.04)
    }

    private var subtleBorder: Color {
        theme.text.opacity(theme.isDarkMode ? 0.11 : 0.07)
    }

    private var pillSurface: Color {
        theme.text.opacity(theme.isDarkMode ? 0.10 : 0.065)
    }

    private var maxVerseCardHeight: CGFloat {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let h = scenes.first(where: { $0.activationState == .foregroundActive })?.screen.bounds.height
            ?? scenes.first?.screen.bounds.height
            ?? 844
        return min(300, max(150, h * 0.30))
        #else
        return 240
        #endif
    }

    public var body: some View {
        let eng = resolvedEngine

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            dismissAccessibilityIdentifier: "which_ayah_done_button",
            onDismiss: {
                controller.stopWhichAyah()
                dismiss()
            }
        ) {
            VStack(spacing: 0) {
                // Crisp centered header with subtle trailing close affordance
                ZStack {
                    Text(
                        RecitationL10n.tr(
                            "sheets:whichAyah.title",
                            engine: eng,
                            language: language,
                            en: "Which ayah?",
                            ar: "أيّ آية هذه؟"
                        )
                    )
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, BayaanScale.ms(48))

                    HStack {
                        Spacer()
                        Button {
                            #if os(iOS)
                            BayaanHaptics.impact(.light)
                            #endif
                            controller.stopWhichAyah()
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: BayaanScale.ms(12.5), weight: .semibold))
                                .foregroundStyle(theme.textSecondary)
                                .frame(width: BayaanScale.ms(30), height: BayaanScale.ms(30))
                                .background(pillSurface, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            RecitationL10n.tr("common:actions.close", engine: eng, language: language, en: "Close", ar: "إغلاق")
                        )
                        .accessibilityIdentifier("which_ayah_close_button")
                    }
                    .padding(.horizontal, BayaanScale.ms(16))
                }
                .frame(maxWidth: .infinity)
                .padding(.top, BayaanScale.ms(12))
                .padding(.bottom, BayaanScale.ms(14))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(theme.text.opacity(0.06))
                        .frame(height: 1)
                }

                // Body with smooth spring transitions across states. It scrolls when large text makes
                // it taller than the sheet.
                ViewThatFits(in: .vertical) {
                    sheetBody
                    ScrollView(showsIndicators: false) {
                        sheetBody
                    }
                }
                .animation(
                    reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.88),
                    value: controller.identifyState.status
                )
            }
            .frame(maxWidth: .infinity)
        }
        .task(id: (controller.identifyState.current ?? controller.identifyState.match)?.keyString ?? "") {
            guard let current = controller.identifyState.current ?? controller.identifyState.match else {
                cachedFoundVerseKey = nil
                cachedFoundVerseText = ""
                return
            }
            if cachedFoundVerseKey == current && !cachedFoundVerseText.isEmpty {
                return
            }
            let engRef = resolvedEngine
            let dsRef = studyService
            let text = await Task.detached(priority: .userInitiated) {
                recitationHafsVerseText(verseKey: current, engine: engRef, studyService: dsRef)
            }.value
            if !Task.isCancelled {
                cachedFoundVerseKey = current
                cachedFoundVerseText = text
            }
        }
        .onAppear {
            let needs = controller.modelManager.needsDownload(includeSecondLook: true)
            askDownloadFirst = needs
            if !needs {
                controller.startWhichAyah()
            }
        }
        .onDisappear {
            pulseActive = false
            controller.stopWhichAyah()
        }
    }

    private var sheetBody: some View {
        VStack(spacing: BayaanScale.ms(16)) {
            if askDownloadFirst == true {
                introBody
            } else {
                identifyBody
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, BayaanScale.ms(20))
        .padding(.top, BayaanScale.ms(20))
        .padding(.bottom, BayaanScale.ms(16))
    }

    // MARK: - Intro (First-Time Download Consent)

    private var introBody: some View {
        let eng = resolvedEngine
        let sizeStr = RecitationL10n.formatNumber(HifzModelArtifact.v1TotalDownloadMB, engine: eng, language: language)

        return VStack(spacing: BayaanScale.ms(18)) {
            VStack(spacing: BayaanScale.ms(14)) {
                introRow(
                    glyph: .featherLock,
                    text: RecitationL10n.tr(
                        "sheets:whichAyah.intro.onDevice",
                        engine: eng,
                        language: language,
                        en: "Recognition runs on your phone. Audio is never uploaded, and it works offline.",
                        ar: "يعمل التعرّف على هاتفك. لا يُرفع الصوت أبدًا، ويعمل دون اتصال."
                    )
                )
                Divider()
                    .overlay(theme.text.opacity(0.06))
                introRow(
                    glyph: .featherDownload,
                    text: RecitationL10n.tr(
                        "sheets:whichAyah.intro.download",
                        params: [TranslationParam(key: "size", value: sizeStr)],
                        engine: eng,
                        language: language,
                        en: "Needs the microphone and a one-time {{size}} MB download.",
                        ar: "يحتاج إلى الميكروفون وتنزيل لمرة واحدة بحجم {{size}} ميغابايت."
                    )
                )
                Divider()
                    .overlay(theme.text.opacity(0.06))
                introRow(
                    glyph: .featherInfo,
                    text: RecitationL10n.tr(
                        "sheets:whichAyah.intro.hafs",
                        engine: eng,
                        language: language,
                        en: "Recognises Hafs recitation. It names the ayah; it does not check tajweed.",
                        ar: "يتعرّف على التلاوة برواية حفص. يحدّد الآية ولا يقيّم التجويد."
                    )
                )
            }
            .padding(BayaanScale.ms(16))
            .background(subtleSurface, in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                    .strokeBorder(subtleBorder, lineWidth: 1)
            )

            VStack(spacing: BayaanScale.ms(8)) {
                primaryButton(
                    label: RecitationL10n.tr(
                        "sheets:whichAyah.intro.start",
                        engine: eng,
                        language: language,
                        en: "Allow microphone and download",
                        ar: "السماح بالميكروفون والتنزيل"
                    ),
                    icon: "mic.fill",
                    accessibilityId: "which_ayah_start_button"
                ) {
                    askDownloadFirst = false
                    controller.startWhichAyah()
                }

                secondaryTextButton(
                    label: RecitationL10n.tr(
                        "sheets:whichAyah.intro.notNow",
                        engine: eng,
                        language: language,
                        en: "Not now",
                        ar: "ليس الآن"
                    ),
                    accessibilityId: "which_ayah_not_now_button"
                ) {
                    dismiss()
                }
            }
        }
    }

    private func introRow(glyph: BayaanSheetVectorGlyph, text: String) -> some View {
        HStack(alignment: .center, spacing: BayaanScale.ms(12)) {
            ZStack {
                Circle()
                    .fill(pillSurface)
                    .frame(width: BayaanScale.ms(34), height: BayaanScale.ms(34))
                BayaanSheetVectorIcon(glyph, size: BayaanScale.ms(16), color: theme.text)
            }

            Text(text)
                .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .regular, language: language))
                .foregroundStyle(theme.textSecondary)
                .lineSpacing(3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Live Identification States

    @ViewBuilder
    private var identifyBody: some View {
        let state = controller.identifyState
        let eng = resolvedEngine

        switch state.status {
        case .found:
            foundAyahBody(state: state)

        case .downloading:
            let fraction = min(1.0, max(0.0, controller.modelManager.state.overallFraction))
            let pctStr = RecitationL10n.formatNumber(Int((fraction * 100).rounded()), engine: eng, language: language)
            VStack(spacing: BayaanScale.ms(14)) {
                ZStack {
                    Circle()
                        .fill(pillSurface)
                        .frame(width: BayaanScale.ms(68), height: BayaanScale.ms(68))
                    BayaanSheetVectorIcon(.featherDownload, size: BayaanScale.ms(26), color: theme.text)
                }

                Text(
                    RecitationL10n.tr(
                        "sheets:whichAyah.downloading",
                        params: [TranslationParam(key: "percent", value: pctStr)],
                        engine: eng,
                        language: language,
                        en: "Downloading the recognition model… {{percent}}%",
                        ar: "جارٍ تنزيل نموذج التعرّف… {{percent}}٪"
                    )
                )
                .font(BayaanFont.ui(size: BayaanScale.ms(15.5), weight: .semibold, language: language))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)

                ProgressView(value: fraction)
                    .progressViewStyle(.linear)
                    .tint(theme.text)
                    .frame(maxWidth: BayaanScale.ms(240))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, BayaanScale.ms(20))

        case .listening, .paused:
            let isListening = state.status == .listening
            VStack(spacing: BayaanScale.ms(16)) {
                ZStack {
                    if isListening && !reduceMotion {
                        Circle()
                            .stroke(theme.text.opacity(pulseActive ? 0.0 : 0.16), lineWidth: 1.5)
                            .frame(width: BayaanScale.ms(76), height: BayaanScale.ms(76))
                            .scaleEffect(pulseActive ? 1.55 : 1.0)
                            .animation(
                                .easeOut(duration: 1.8).repeatForever(autoreverses: false),
                                value: pulseActive
                            )

                        Circle()
                            .stroke(theme.text.opacity(pulseActive ? 0.0 : 0.12), lineWidth: 1.5)
                            .frame(width: BayaanScale.ms(76), height: BayaanScale.ms(76))
                            .scaleEffect(pulseActive ? 1.32 : 1.0)
                            .animation(
                                .easeOut(duration: 1.8).delay(0.45).repeatForever(autoreverses: false),
                                value: pulseActive
                            )
                    }

                    Circle()
                        .fill(isListening ? theme.text.opacity(0.08) : pillSurface)
                        .frame(width: BayaanScale.ms(76), height: BayaanScale.ms(76))
                        .overlay(
                            Circle()
                                .strokeBorder(theme.text.opacity(isListening ? 0.14 : 0.08), lineWidth: 1)
                        )

                    BayaanSheetVectorIcon(
                        isListening ? .featherMic : .featherPause,
                        size: BayaanScale.ms(28),
                        color: theme.text
                    )
                }
                .frame(height: BayaanScale.ms(118))
                .onAppear {
                    if isListening && !reduceMotion {
                        pulseActive = false
                        DispatchQueue.main.async {
                            pulseActive = true
                        }
                    }
                }
                .onChange(of: isListening) { _, active in
                    pulseActive = active && !reduceMotion
                }

                VStack(spacing: BayaanScale.ms(6)) {
                    Text(
                        isListening
                            ? RecitationL10n.tr("sheets:whichAyah.listening", engine: eng, language: language, en: "Listening…", ar: "جارٍ الاستماع…")
                            : RecitationL10n.tr("sheets:whichAyah.paused", engine: eng, language: language, en: "Paused until the call or audio ends…", ar: "متوقف مؤقتًا حتى ينتهي الاتصال أو الصوت…")
                    )
                    .font(BayaanFont.ui(size: BayaanScale.ms(17), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)

                    if isListening {
                        Text(
                            RecitationL10n.tr(
                                "sheets:whichAyah.listeningHint",
                                engine: eng,
                                language: language,
                                en: "Recite, or hold your phone near the reciter.",
                                ar: "اتلُ، أو قرّب هاتفك من القارئ."
                            )
                        )
                        .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if isListening {
                    Button {
                        #if os(iOS)
                        BayaanHaptics.impact(.light)
                        #endif
                        controller.stopWhichAyah()
                    } label: {
                        HStack(spacing: BayaanScale.ms(6)) {
                            Image(systemName: "stop.fill")
                                .font(.system(size: BayaanScale.ms(11), weight: .semibold))
                            Text(RecitationL10n.tr("common:actions.stop", engine: eng, language: language, en: "Stop", ar: "إيقاف"))
                                .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .semibold, language: language))
                        }
                        .foregroundStyle(theme.text)
                        .padding(.horizontal, BayaanScale.ms(20))
                        .padding(.vertical, BayaanScale.ms(9))
                        .background(pillSurface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, BayaanScale.ms(4))
                    .accessibilityIdentifier("which_ayah_stop_button")
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, BayaanScale.ms(8))

        case .stopped:
            statusActionBody(
                symbolName: "waveform.slash",
                title: RecitationL10n.tr("sheets:whichAyah.stopped", engine: eng, language: language, en: "Listening stopped.", ar: "توقف الاستماع."),
                hint: nil,
                buttonTitle: RecitationL10n.tr("sheets:whichAyah.listenAgain", engine: eng, language: language, en: "Listen again", ar: "استمع مرة أخرى"),
                buttonIcon: "mic.fill",
                accessibilityId: "which_ayah_retry_button"
            ) {
                controller.startWhichAyah()
            }

        case .notFound:
            statusActionBody(
                symbolName: "magnifyingglass",
                title: RecitationL10n.tr("sheets:whichAyah.notFound", engine: eng, language: language, en: "Couldn't place that recitation.", ar: "تعذّر تحديد موضع هذه التلاوة."),
                hint: RecitationL10n.tr("sheets:whichAyah.notFoundHint", engine: eng, language: language, en: "Try closer to the reciter, with less noise around.", ar: "جرّب الاقتراب من القارئ مع ضجيج أقل."),
                buttonTitle: RecitationL10n.tr("common:actions.tryAgain", engine: eng, language: language, en: "Try again", ar: "حاول مجددًا"),
                buttonIcon: "arrow.clockwise",
                accessibilityId: "which_ayah_retry_button"
            ) {
                controller.startWhichAyah()
            }

        case .error:
            let isPermission = state.errorCode == .permission
            statusActionBody(
                symbolName: isPermission ? "mic.slash.fill" : "exclamationmark.triangle.fill",
                title: RecitationL10n.identifyErrorMessage(state.errorCode ?? .other, engine: eng, language: language),
                hint: nil,
                buttonTitle: isPermission
                    ? RecitationL10n.tr("sheets:whichAyah.openSettings", engine: eng, language: language, en: "Open Settings", ar: "فتح الإعدادات")
                    : RecitationL10n.tr("common:actions.tryAgain", engine: eng, language: language, en: "Try again", ar: "حاول مجددًا"),
                buttonIcon: isPermission ? "gearshape.fill" : "arrow.clockwise",
                accessibilityId: isPermission ? "which_ayah_open_settings_button" : "which_ayah_retry_button"
            ) {
                if isPermission {
                    openAppSettings()
                } else {
                    controller.startWhichAyah()
                }
            }

        case .idle, .loading:
            VStack(spacing: BayaanScale.ms(14)) {
                ZStack {
                    Circle()
                        .fill(pillSurface)
                        .frame(width: BayaanScale.ms(76), height: BayaanScale.ms(76))
                    ProgressView()
                        .controlSize(.regular)
                        .tint(theme.text)
                }
                .frame(height: BayaanScale.ms(118))

                Text(RecitationL10n.tr("sheets:whichAyah.loading", engine: eng, language: language, en: "Getting ready…", ar: "جارٍ التجهيز…"))
                    .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, BayaanScale.ms(8))
        }
    }

    // MARK: - Found Ayah Presentation

    @ViewBuilder
    private func foundAyahBody(state: IdentifyUiState) -> some View {
        let eng = resolvedEngine
        if let current = state.current ?? state.match {
            let surahName = recitationSurahDisplayName(current.surah, engine: eng, language: language)
            let ayahStr = RecitationL10n.formatNumber(Int(current.ayah), engine: eng, language: language)
            let verseText = (cachedFoundVerseKey == current) ? cachedFoundVerseText : ""
            let arabicStyle = StudyArabicStyle(engine: eng)
            let ayahSize = BayaanScale.ms(23)

            VStack(spacing: BayaanScale.ms(14)) {
                // Clean Surah · Ayah pill badge
                Text(
                    RecitationL10n.tr(
                        "sheets:whichAyah.ayahHeading",
                        params: [
                            TranslationParam(key: "surah", value: surahName),
                            TranslationParam(key: "ayah", value: ayahStr),
                        ],
                        engine: eng,
                        language: language,
                        en: "{{surah}} · Ayah {{ayah}}",
                        ar: "{{surah}} · الآية {{ayah}}"
                    )
                )
                .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .semibold, language: language))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)
                .padding(.horizontal, BayaanScale.ms(14))
                .padding(.vertical, BayaanScale.ms(6))
                .background(pillSurface, in: Capsule())

                // Crisp Digital Khatt Mushaf Arabic verse card (bounded scroll for long ayat like 2:282)
                if !verseText.isEmpty {
                    let isLongVerse = verseText.count > 160
                    Group {
                        if isLongVerse {
                            ScrollView(showsIndicators: true) {
                                Text(verseText)
                                    .font(arabicStyle.font(size: ayahSize, isMushafText: true))
                                    .studyArabicWeight(arabicStyle.weight, size: ayahSize)
                                    .foregroundStyle(theme.text)
                                    .lineSpacing(10)
                                    .multilineTextAlignment(.center)
                                    .environment(\.layoutDirection, .rightToLeft)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, BayaanScale.ms(16))
                                    .padding(.horizontal, BayaanScale.ms(16))
                            }
                            .frame(maxHeight: maxVerseCardHeight)
                        } else {
                            Text(verseText)
                                .font(arabicStyle.font(size: ayahSize, isMushafText: true))
                                .studyArabicWeight(arabicStyle.weight, size: ayahSize)
                                .foregroundStyle(theme.text)
                                .lineSpacing(10)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .environment(\.layoutDirection, .rightToLeft)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, BayaanScale.ms(18))
                                .padding(.horizontal, BayaanScale.ms(16))
                        }
                    }
                    .background(subtleSurface, in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                            .strokeBorder(subtleBorder, lineWidth: 1)
                    )
                }

                // Identical-ayah ("twins") wrapping chips
                if !state.twins.isEmpty {
                    VStack(spacing: BayaanScale.ms(8)) {
                        Text(
                            RecitationL10n.tr(
                                "sheets:whichAyah.twinsTitle",
                                engine: eng,
                                language: language,
                                en: "The same words are also at",
                                ar: "الكلمات نفسها موجودة أيضًا في"
                            )
                        )
                        .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.center)

                        WhichAyahFlowLayout(horizontalSpacing: BayaanScale.ms(8), verticalSpacing: BayaanScale.ms(8)) {
                            ForEach(state.twins.prefix(Self.maxTwinChips), id: \.self) { twin in
                                Button {
                                    #if os(iOS)
                                    BayaanHaptics.impact(.light)
                                    #endif
                                    controller.stopWhichAyah()
                                    dismiss()
                                    onOpenInMushaf(twin, false)
                                } label: {
                                    Text(RecitationL10n.localizeDigits(twin.keyString, language: language))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                                        .foregroundStyle(theme.text)
                                        .padding(.horizontal, BayaanScale.ms(12))
                                        .padding(.vertical, BayaanScale.ms(6))
                                        .background(pillSurface, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            if state.twins.count > Self.maxTwinChips {
                                let moreStr = RecitationL10n.formatNumber(state.twins.count - Self.maxTwinChips, engine: eng, language: language)
                                Text(
                                    RecitationL10n.tr(
                                        "sheets:whichAyah.twinsMore",
                                        params: [TranslationParam(key: "n", value: moreStr)],
                                        engine: eng,
                                        language: language,
                                        en: "+{{n}}",
                                        ar: "+{{n}}"
                                    )
                                )
                                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                                .foregroundStyle(theme.textSecondary)
                                .padding(.horizontal, BayaanScale.ms(12))
                                .padding(.vertical, BayaanScale.ms(6))
                                .background(subtleSurface, in: Capsule())
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.top, BayaanScale.ms(2))
                }

                // Action buttons
                VStack(spacing: BayaanScale.ms(10)) {
                    primaryButton(
                        label: RecitationL10n.tr("sheets:whichAyah.openMushaf", engine: eng, language: language, en: "Open in mushaf", ar: "افتح في المصحف"),
                        icon: "book.pages",
                        accessibilityId: "which_ayah_open_mushaf_button"
                    ) {
                        controller.stopWhichAyah()
                        dismiss()
                        onOpenInMushaf(current, false)
                    }

                    // Strictly Hafs-only gated (`WhichAyahSheet.tsx:350,418-424`)
                    if isHafsMushaf {
                        Button {
                            #if os(iOS)
                            BayaanHaptics.impact(.light)
                            #endif
                            controller.stopWhichAyah()
                            dismiss()
                            onOpenInMushaf(current, true)
                        } label: {
                            HStack(spacing: BayaanScale.ms(8)) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: BayaanScale.ms(13), weight: .semibold))
                                Text(RecitationL10n.tr("sheets:verseActions.playFromHere", engine: eng, language: language, en: "Play from Here", ar: "التشغيل من هنا"))
                                    .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .semibold, language: language))
                            }
                            .foregroundStyle(theme.text)
                            .frame(maxWidth: .infinity)
                            .frame(height: BayaanScale.ms(46))
                            .background(pillSurface, in: RoundedRectangle(cornerRadius: BayaanScale.ms(13), style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("which_ayah_play_from_here_button")
                    }

                    if state.micOn {
                        HStack(spacing: BayaanScale.ms(8)) {
                            ProgressView()
                                .controlSize(.small)
                                .tint(theme.textSecondary)
                            Text(RecitationL10n.tr("sheets:whichAyah.following", engine: eng, language: language, en: "Following the recitation", ar: "يتابع التلاوة"))
                                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                                .foregroundStyle(theme.textSecondary)
                        }
                        .padding(.top, BayaanScale.ms(4))
                    } else {
                        secondaryTextButton(
                            label: RecitationL10n.tr("sheets:whichAyah.listenAgain", engine: eng, language: language, en: "Listen again", ar: "استمع مرة أخرى"),
                            accessibilityId: "which_ayah_retry_button"
                        ) {
                            controller.startWhichAyah()
                        }
                    }
                }
                .padding(.top, BayaanScale.ms(2))
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Reusable Polished Status & Button Helpers

    private func statusActionBody(
        symbolName: String,
        title: String,
        hint: String?,
        buttonTitle: String,
        buttonIcon: String,
        accessibilityId: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: BayaanScale.ms(14)) {
            ZStack {
                Circle()
                    .fill(pillSurface)
                    .frame(width: BayaanScale.ms(60), height: BayaanScale.ms(60))
                Image(systemName: symbolName)
                    .font(.system(size: BayaanScale.ms(22), weight: .medium))
                    .foregroundStyle(theme.text)
            }
            .padding(.top, BayaanScale.ms(4))

            VStack(spacing: BayaanScale.ms(6)) {
                Text(title)
                    .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                if let hint, !hint.isEmpty {
                    Text(hint)
                        .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            primaryButton(
                label: buttonTitle,
                icon: buttonIcon,
                accessibilityId: accessibilityId,
                action: action
            )
            .padding(.top, BayaanScale.ms(4))
        }
        .frame(maxWidth: .infinity)
    }

    private func primaryButton(
        label: String,
        icon: String?,
        accessibilityId: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            #if os(iOS)
            BayaanHaptics.impact(.light)
            #endif
            action()
        } label: {
            HStack(spacing: BayaanScale.ms(8)) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: BayaanScale.ms(14), weight: .semibold))
                }
                Text(label)
                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
            }
            .foregroundStyle(ctaForeground)
            .frame(maxWidth: .infinity)
            .frame(height: BayaanScale.ms(50))
            .background(
                ctaBackground,
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityId)
    }

    private func secondaryTextButton(
        label: String,
        accessibilityId: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            #if os(iOS)
            BayaanHaptics.impact(.light)
            #endif
            action()
        } label: {
            Text(label)
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                .foregroundStyle(theme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.ms(10))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityId)
    }
}

@MainActor
private func openAppSettings() {
    #if os(iOS)
    if let url = URL(string: UIApplication.openSettingsURLString) {
        UIApplication.shared.open(url)
    }
    #endif
}

// MARK: - Exact Paragraph Text (`RecitationIntroSheet.tsx` & `WhichAyahSheet.tsx` 1:1)

/// Renders multi-line UI copy with exact `lineHeight` and greedy word wrapping
/// (`lineBreakStrategy = []`), matching React Native's `RCTTextView` without iOS SwiftUI
/// `Text`'s automatic orphan/widow `.pushOut` line-break strategy.
private struct RecitationParagraphText: View {
    let text: String
    let fontSize: CGFloat
    let lineHeight: CGFloat
    let color: Color
    let language: LanguageCode

    var body: some View {
        #if os(iOS)
        RecitationUILabelWrapper(
            text: text,
            fontSize: fontSize,
            lineHeight: lineHeight,
            color: color,
            language: language
        )
        #else
        Text(text)
            .font(BayaanFont.ui(size: fontSize, weight: .regular, language: language))
            .foregroundStyle(color)
            .lineSpacing(max(0, lineHeight - fontSize * 1.36))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        #endif
    }
}

#if os(iOS)
private struct RecitationUILabelWrapper: UIViewRepresentable {
    let text: String
    let fontSize: CGFloat
    let lineHeight: CGFloat
    let color: Color
    let language: LanguageCode

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.lineBreakStrategy = []
        label.backgroundColor = .clear
        label.isOpaque = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        label.setContentHuggingPriority(.required, for: .vertical)
        applyText(to: label)
        return label
    }

    func updateUIView(_ uiView: UILabel, context: Context) {
        applyText(to: uiView)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: UILabel,
        context: Context
    ) -> CGSize? {
        applyText(to: uiView)
        guard let proposedWidth = proposal.width else {
            uiView.preferredMaxLayoutWidth = 0
            let ideal = uiView.sizeThatFits(
                CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            )
            return CGSize(width: ceil(ideal.width), height: ceil(ideal.height))
        }
        if proposedWidth <= 0 {
            return CGSize(width: 0, height: ceil(lineHeight))
        }
        if !proposedWidth.isFinite {
            uiView.preferredMaxLayoutWidth = 0
            let ideal = uiView.sizeThatFits(
                CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            )
            return CGSize(width: ceil(ideal.width), height: ceil(ideal.height))
        }
        uiView.preferredMaxLayoutWidth = proposedWidth
        let fitted = uiView.sizeThatFits(
            CGSize(width: proposedWidth, height: CGFloat.greatestFiniteMagnitude)
        )
        return CGSize(width: proposedWidth, height: ceil(fitted.height))
    }

    private func applyText(to label: UILabel) {
        let uiFont: UIFont = {
            if let name = BayaanFont.fontName(for: language, weight: .regular),
               let custom = UIFont(name: name, size: fontSize)
            {
                return custom
            }
            return UIFont.systemFont(ofSize: fontSize, weight: .regular)
        }()
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineBreakStrategy = []
        paragraph.baseWritingDirection = language.isRTL ? .rightToLeft : .leftToRight
        paragraph.alignment = language.isRTL ? .right : .left

        let baselineOffset = max(0, (lineHeight - uiFont.lineHeight) * 0.5)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: uiFont,
            .foregroundColor: UIColor(color),
            .paragraphStyle: paragraph,
            .baselineOffset: baselineOffset,
        ]
        label.semanticContentAttribute = language.isRTL ? .forceRightToLeft : .forceLeftToRight
        label.lineBreakStrategy = []
        label.attributedText = NSAttributedString(string: text, attributes: attrs)
        label.accessibilityLabel = text
    }
}
#endif
