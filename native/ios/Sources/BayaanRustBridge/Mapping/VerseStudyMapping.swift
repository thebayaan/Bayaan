import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiQuranRoot {
    func toCoreModel() -> BayaanCoreModels.QuranRootModel {
        BayaanCoreModels.QuranRootModel(id: id, root: root, words: words, ayahs: ayahs)
    }
}

extension BayaanFFI.FfiQuranLemma {
    func toCoreModel() -> BayaanCoreModels.QuranRootLemmaModel {
        BayaanCoreModels.QuranRootLemmaModel(
            id: id,
            rootId: rootId,
            lemma: lemma,
            words: words,
            ayahs: ayahs,
            postings: ""
        )
    }
}
