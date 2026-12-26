import BayaanCoreModels
import Foundation

/// Finds the names of Allah in a verse text (Rust `find_text_allah_name_spans`). A data source that
/// does adds the divine-name colour to the sheet's verse preview.
public protocol VerseTextAllahNameSource {
    func allahNameSpans(inText text: String) -> [AllahNameSpanModel]
}
