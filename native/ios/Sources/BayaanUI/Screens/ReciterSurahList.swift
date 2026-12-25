import BayaanCoreModels

/// The surahs a reciter page lists, kept in state so that `body` does not build them on every render.
struct ReciterSurahList {
    var ids: [UInt16] = []
    var built = BuiltSurahListModel(items: [], stickyIndices: [])
    var orderedSurahs: [SurahMeta] = []
}
