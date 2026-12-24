// @ai-generated
import BayaanCoreModels
import Observation
import SwiftUI

// MARK: - Remove Confirmations of the Downloads Screens

/// What a remove confirmation is about.
enum DownloadRemovalTarget: Hashable, Sendable {
    case all
    case reciter(id: String)
    /// `DownloadedSurahModel.id`
    case surah(downloadId: String)
}

/// Holds the open remove confirmation of a downloads screen.
///
/// On iPhone the choice is made in the options sheet, and UIKit drops a dialog presented while that
/// sheet is still closing, so the request waits for the sheet's `onDismiss`. Native iPad menus have no
/// sheet and open the confirmation at once.
@MainActor
@Observable
final class DownloadRemovalPrompt {
    private(set) var target: DownloadRemovalTarget?
    @ObservationIgnored private var isOptionsSheetOpen = false
    @ObservationIgnored private var requestedInSheet: DownloadRemovalTarget?

    func presentOptions(_ model: OptionsMenuModel, on coordinator: BayaanSheetCoordinator) {
        // A target whose row has gone must not open its dialog when the row comes back.
        target = nil
        requestedInSheet = nil
        isOptionsSheetOpen = true
        coordinator.present(
            .downloadOptions(model: model),
            onDismiss: { [weak self] in self?.optionsSheetDidClose() }
        )
    }

    func request(_ target: DownloadRemovalTarget) {
        if isOptionsSheetOpen {
            requestedInSheet = target
        } else {
            self.target = target
        }
    }

    func close(_ target: DownloadRemovalTarget) {
        if self.target == target {
            self.target = nil
        }
    }

    private func optionsSheetDidClose() {
        isOptionsSheetOpen = false
        if let requestedInSheet {
            target = requestedInSheet
        }
        requestedInSheet = nil
    }
}

/// The confirmation for one target. It sits on the row or button that asked, because iPad points the
/// popover at the view that has the dialog.
struct DownloadRemovalDialog: ViewModifier {
    @Environment(\.bayaanLanguage) private var language

    let target: DownloadRemovalTarget
    let prompt: DownloadRemovalPrompt
    let engine: any BayaanEngineProtocol
    let reciterName: String
    let onConfirm: () -> Void

    init(
        target: DownloadRemovalTarget,
        prompt: DownloadRemovalPrompt,
        engine: any BayaanEngineProtocol,
        reciterName: String = "",
        onConfirm: @escaping () -> Void
    ) {
        self.target = target
        self.prompt = prompt
        self.engine = engine
        self.reciterName = reciterName
        self.onConfirm = onConfirm
    }

    func body(content: Content) -> some View {
        content
            .confirmationDialog(title, isPresented: isPresented, titleVisibility: .visible) {
                Button(removeLabel, role: .destructive) {
                    // Removing the download can take this row off screen before SwiftUI closes the dialog.
                    prompt.close(target)
                    onConfirm()
                }
                Button(cancelLabel, role: .cancel) {}
            } message: {
                Text(message)
            }
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { prompt.target == target },
            set: { if !$0 { prompt.close(target) } }
        )
    }

    private var title: String {
        switch target {
        case .all, .reciter:
            return CollectionCategoryKind.t(
                engine,
                "collection:downloadsScreen.removeAllTitle",
                fallback: "Remove All Downloads?",
                arFallback: "إزالة كل التنزيلات؟",
                language: language
            )
        case .surah:
            return CollectionCategoryKind.t(
                engine,
                "sheets:downloadOptions.removeTitle",
                fallback: "Remove Download",
                arFallback: "حذف التنزيل",
                language: language
            )
        }
    }

    private var message: String {
        switch target {
        case .all:
            return CollectionCategoryKind.t(
                engine,
                "collection:downloadsScreen.removeAllConfirm",
                fallback: "This deletes every downloaded surah from this device. You can download them again later.",
                arFallback: "سيؤدي هذا إلى حذف جميع السور المنزّلة من هذا الجهاز. يمكنك تنزيلها مرة أخرى لاحقًا.",
                language: language
            )
        case .reciter:
            return CollectionCategoryKind.tWith(
                engine,
                "collection:downloadsScreen.removeReciterConfirm",
                params: [TranslationParam(key: "reciter", value: reciterName)],
                fallback: "This deletes every downloaded surah by {{reciter}} from this device. You can download them again later.",
                arFallback: "سيؤدي هذا إلى حذف جميع السور المنزّلة للقارئ {{reciter}} من هذا الجهاز. يمكنك تنزيلها مرة أخرى لاحقًا.",
                language: language
            )
        case .surah:
            return CollectionCategoryKind.t(
                engine,
                "sheets:downloadOptions.removeMessage",
                fallback: "Are you sure you want to remove this download?",
                arFallback: "هل أنت متأكد من حذف هذا التنزيل؟",
                language: language
            )
        }
    }

    private var removeLabel: String {
        CollectionCategoryKind.t(
            engine,
            "common:actions.remove",
            fallback: "Remove",
            arFallback: "إزالة",
            language: language
        )
    }

    private var cancelLabel: String {
        CollectionCategoryKind.t(
            engine,
            "common:actions.cancel",
            fallback: "Cancel",
            arFallback: "إلغاء",
            language: language
        )
    }
}
