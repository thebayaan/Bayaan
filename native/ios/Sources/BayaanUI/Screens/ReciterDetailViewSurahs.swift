import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Surah Options (`surahOptions.tsx:204-300`)

enum ReciterSurahAction: String, Sendable {
    case love
    case download
    case queue
    case collection
    case share
    case surahInfo = "surah_info"
    case play
    case mushaf
    case removeDownload = "remove_download"
}

/// The one option list behind a surah's row menu, its iPad long press and its card.
@MainActor
enum ReciterSurahOptions {
    /// The shipped app's options in its order, then what only this app offers.
    /// `hasRewayah` is false while the reciter has no recitation to love, download, queue or share.
    static func items(
        hasRewayah: Bool,
        isLoved: Bool,
        isDownloaded: Bool,
        isDownloading: Bool,
        downloadProgress: Double,
        canOpenMushaf: Bool,
        engine: any BayaanEngineProtocol,
        language: LanguageCode,
        perform: @escaping (ReciterSurahAction) -> Void
    ) -> [CollectionOptionItem] {
        func text(_ key: String, en: String, ar: String) -> String {
            BayaanLocalizedText.t(engine, key, language: language, en: en, ar: ar)
        }
        func item(_ action: ReciterSurahAction, _ label: String, systemImage: String) -> CollectionOptionItem {
            CollectionOptionItem(id: action.rawValue, label: label, systemImage: systemImage) {
                perform(action)
            }
        }

        var items: [CollectionOptionItem] = []
        if hasRewayah {
            items.append(
                item(
                    .love,
                    isLoved
                        ? text("sheets:options.removeFromLoved", en: "Remove from Loved", ar: "إزالة من المحبّبة")
                        : text("sheets:options.addToLoved", en: "Add to Loved", ar: "إضافة إلى المحبّبة"),
                    systemImage: isLoved ? "heart.fill" : "heart"
                )
            )
            items.append(
                CollectionOptionItem(
                    id: ReciterSurahAction.download.rawValue,
                    label: downloadLabel(
                        isDownloaded: isDownloaded,
                        isDownloading: isDownloading,
                        progress: downloadProgress,
                        engine: engine,
                        language: language
                    ),
                    systemImage: isDownloaded ? "checkmark.circle" : "arrow.down.circle",
                    isDisabled: isDownloaded || isDownloading
                ) {
                    perform(.download)
                }
            )
            items.append(
                item(
                    .queue,
                    text("sheets:options.addToQueue", en: "Add to Queue", ar: "إضافة إلى قائمة الانتظار"),
                    systemImage: "text.badge.plus"
                )
            )
            items.append(
                item(
                    .collection,
                    text("sheets:options.addToCollection", en: "Add to Collection", ar: "إضافة إلى مكتبتي"),
                    systemImage: "plus.circle"
                )
            )
            items.append(
                item(
                    .share,
                    text("common:actions.share", en: "Share", ar: "مشاركة"),
                    systemImage: "square.and.arrow.up"
                )
            )
        }
        items.append(
            item(
                .surahInfo,
                text("sheets:options.learnAboutSurah", en: "Learn About Surah", ar: "تعرّف على السورة"),
                systemImage: "info.circle"
            )
        )
        if hasRewayah {
            items.append(
                item(.play, text("sheets:options.playNow", en: "Play Now", ar: "تشغيل الآن"), systemImage: "play")
            )
        }
        if canOpenMushaf {
            items.append(
                item(
                    .mushaf,
                    text("sheets:whichAyah.openMushaf", en: "Open in mushaf", ar: "افتح في المصحف"),
                    systemImage: "book.pages"
                )
            )
        }
        if hasRewayah, isDownloaded {
            items.append(
                CollectionOptionItem(
                    id: ReciterSurahAction.removeDownload.rawValue,
                    label: text("sheets:downloadOptions.removeTitle", en: "Remove Download", ar: "حذف التنزيل"),
                    systemImage: "trash",
                    isDestructive: true
                ) {
                    perform(.removeDownload)
                }
            )
        }
        return items
    }

    private static func downloadLabel(
        isDownloaded: Bool,
        isDownloading: Bool,
        progress: Double,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        if isDownloading {
            let value = Int((min(1, max(0, progress)) * 100).rounded())
            let percent = engine.localizeDigits(language: language, text: "\(value)")
            return BayaanLocalizedText.tWith(
                engine,
                "sheets:options.downloading",
                params: [TranslationParam(key: "percent", value: percent)],
                language: language,
                en: "Downloading \(percent)%",
                ar: "جارٍ التنزيل \(percent)٪"
            )
        }
        if isDownloaded {
            return BayaanLocalizedText.t(
                engine,
                "sheets:options.downloaded",
                language: language,
                en: "Downloaded",
                ar: "تم التنزيل"
            )
        }
        return BayaanLocalizedText.t(
            engine,
            "common:actions.download",
            language: language,
            en: "Download",
            ar: "تنزيل"
        )
    }
}

/// The options as buttons of a native menu.
struct ReciterSurahMenuButtons: View {
    let items: [CollectionOptionItem]

    var body: some View {
        ForEach(items) { item in
            Button(role: item.isDestructive ? .destructive : nil, action: item.action) {
                Label(item.label, systemImage: item.systemImage)
            }
            .disabled(item.isDisabled)
        }
    }
}

/// Opens the surah's options on a long press where the shipped app has native menus (iPad). On iPhone
/// its surah rows have no long press.
struct ReciterSurahRowLongPressModifier: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let items: () -> [CollectionOptionItem]

    @ViewBuilder
    func body(content: Content) -> some View {
        if BayaanOptionsMenuPlatform.prefersNativeMenu(horizontalSizeClass: horizontalSizeClass) {
            content.contextMenu {
                ReciterSurahMenuButtons(items: items())
            }
        } else {
            content
        }
    }
}

// MARK: - Remove Download Confirmation

struct ReciterSurahRemoveDownloadModifier: ViewModifier {
    @Environment(\.bayaanLanguage) private var language

    let engine: any BayaanEngineProtocol
    let onRemove: (SurahMeta) -> Void
    @Binding var surah: SurahMeta?

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                title,
                isPresented: isPresented,
                titleVisibility: .visible,
                presenting: surah
            ) { surah in
                Button(removeLabel, role: .destructive) {
                    onRemove(surah)
                }
                Button(cancelLabel, role: .cancel) {}
            } message: { _ in
                Text(message)
            }
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { surah != nil },
            set: { if !$0 { surah = nil } }
        )
    }

    private var title: String {
        BayaanLocalizedText.t(
            engine,
            "sheets:downloadOptions.removeTitle",
            language: language,
            en: "Remove Download",
            ar: "حذف التنزيل"
        )
    }

    private var removeLabel: String {
        BayaanLocalizedText.t(engine, "common:actions.remove", language: language, en: "Remove", ar: "إزالة")
    }

    private var cancelLabel: String {
        BayaanLocalizedText.t(engine, "common:actions.cancel", language: language, en: "Cancel", ar: "إلغاء")
    }

    private var message: String {
        BayaanLocalizedText.t(
            engine,
            "sheets:downloadOptions.removeMessage",
            language: language,
            en: "Are you sure you want to remove this download?",
            ar: "هل أنت متأكد من حذف هذا التنزيل؟"
        )
    }
}

// MARK: - Presenting After The Options Sheet

@MainActor
enum ReciterOptionsSheetCloser {
    /// Waits until the options sheet on top has closed. It reports the choice before closing, and UIKit
    /// drops a dialog or share sheet presented in the meantime.
    static func waitUntilClosed() async {
        #if os(iOS)
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?
            .windows.first(where: \.isKeyWindow)
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        guard let sheet = top else { return }
        for _ in 0..<40 where sheet.presentingViewController != nil {
            try? await Task.sleep(for: .milliseconds(50))
        }
        #endif
    }
}
