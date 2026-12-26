import BayaanCoreModels
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#endif

// MARK: - Canonical Recitation Metadata Options (`constants/recitationOptions.ts` + `data/rewayat.ts`)

enum BayaanUploadMetadataOptions {
    static let defaultRewayah = "Hafs A'n Assem"
    static let defaultStyle = "murattal"

    /// The same types as `importAudio.ts`. `.audio` would also offer files that cannot play, such as MIDI.
    static let importContentTypes: [UTType] = {
        var types: [UTType] = [.mp3, .mpeg4Audio, .wav]
        for fileExtension in ["m4a", "aac"] {
            if let type = UTType(filenameExtension: fileExtension, conformingTo: .audio) {
                types.append(type)
            }
        }
        return types
    }()

    static let rewayat21: [(raw: String, slug: String)] = [
        ("Hafs A'n Assem", "hafs-an-assem"),
        ("Warsh A'n Nafi'", "warsh-an-nafi"),
        ("Qalon A'n Nafi'", "qalon-an-nafi"),
        ("Albizi A'n Ibn Katheer", "albizi-an-ibn-katheer"),
        ("Qunbol A'n Ibn Katheer", "qunbol-an-ibn-katheer"),
        ("Aldori A'n Abi Amr", "aldori-an-abi-amr"),
        ("Assosi A'n Abi Amr", "assosi-an-abi-amr"),
        ("Ibn Thakwan A'n Ibn Amer", "ibn-thakwan-an-ibn-amer"),
        ("Hesham A'n Ibn Amer", "hesham-an-ibn-amer"),
        ("Shu'bah A'n Assem", "shubah-an-assem"),
        ("Khalaf A'n Hamzah", "khalaf-an-hamzah"),
        ("Khallad A'n Hamzah", "khallad-an-hamzah"),
        ("AlDorai A'n Al-Kisa'ai", "aldorai-an-alkisaai"),
        ("Abu Al-Harith A'n Al-Kisa'i", "abu-al-harith-an-alkisai"),
        ("Ibn Jammaz A'n Abi Ja'far", "ibn-jammaz-an-abi-jafar"),
        ("Ibn Wardan A'n Abi Ja'far", "ibn-wardan-an-abi-jafar"),
        ("Rowis and Rawh A'n Yakoob Al Hadrami", "rowis-rawh-an-yakoob"),
        ("Rawh A'n Ya'qub", "rawh-an-yaqub"),
        ("Ruwais A'n Ya'qub", "ruwais-an-yaqub"),
        ("Idris A'n Khalaf Al-Bazzar", "idris-an-khalaf"),
        ("Ishaq A'n Khalaf Al-Bazzar", "ishaq-an-khalaf"),
    ]

    static let styles4: [(id: String, fallback: String)] = [
        ("murattal", "Murattal"),
        ("mojawwad", "Mojawwad"),
        ("molim", "Molim"),
        ("hadr", "Hadr"),
    ]

    static func localizedRewayah(_ raw: String, engine: any BayaanEngineProtocol, language: LanguageCode) -> String {
        M5Formatting.localizedRewayahName(
            slug: raw,
            fallback: raw,
            engine: engine,
            language: language
        )
    }

    static func localizedCategory(
        _ category: UserUploadCategoryKind,
        forOrganize: Bool = false,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        switch category {
        case .dua:
            if forOrganize {
                return CollectionCategoryKind.t(engine, "sheets:organize.categoryDua", fallback: "Du'a", arFallback: "دعاء", language: language)
            }
            return CollectionCategoryKind.t(engine, "collection:uploadsScreen.category.dua", fallback: "Dua", arFallback: "دعاء", language: language)
        case .lecture:
            return CollectionCategoryKind.t(engine, "sheets:uploads.categories.lecture", fallback: "Lecture", arFallback: "محاضرة", language: language)
        case .tafsir:
            return CollectionCategoryKind.t(engine, "sheets:uploads.categories.tafsir", fallback: "Tafsir", arFallback: "تفسير", language: language)
        case .other:
            return CollectionCategoryKind.t(engine, "sheets:uploads.categories.other", fallback: "Other", arFallback: "أخرى", language: language)
        }
    }
}

// MARK: - Native `UIDocumentPickerViewController` Wrapper (iOS Audio Import)

#if os(iOS)
public struct BayaanAudioDocumentPicker: UIViewControllerRepresentable {
    public let allowsMultipleSelection: Bool
    public let onPickURLs: ([URL]) -> Void
    public let onCancel: () -> Void

    public init(
        allowsMultipleSelection: Bool = true,
        onPickURLs: @escaping ([URL]) -> Void,
        onCancel: @escaping () -> Void = {}
    ) {
        self.allowsMultipleSelection = allowsMultipleSelection
        self.onPickURLs = onPickURLs
        self.onCancel = onCancel
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(onPickURLs: onPickURLs, onCancel: onCancel)
    }

    public func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: BayaanUploadMetadataOptions.importContentTypes,
            asCopy: true
        )
        picker.allowsMultipleSelection = allowsMultipleSelection
        picker.delegate = context.coordinator
        NSLog("BayaanPicker: made")
        return picker
    }

    public func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    @MainActor
    public final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPickURLs: ([URL]) -> Void
        let onCancel: () -> Void

        init(onPickURLs: @escaping ([URL]) -> Void, onCancel: @escaping () -> Void) {
            self.onPickURLs = onPickURLs
            self.onCancel = onCancel
        }

        public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            NSLog("BayaanPicker: picked %d", urls.count)
            onPickURLs(urls)
        }

        public func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            NSLog("BayaanPicker: cancelled")
            onCancel()
        }
    }
}
#endif
