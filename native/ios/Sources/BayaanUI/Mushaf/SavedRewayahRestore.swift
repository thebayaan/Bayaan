import BayaanCoreModels

extension MushafReaderStore {
    /// Shows the rewayah a verse was saved in, and says so, before that verse opens
    /// (`services/verse-annotations/restoreSavedRewayah.ts`).
    func restoreSavedRewayah(_ saved: RewayahId) {
        guard rewayah != saved else { return }
        let previousRenderer = renderer
        setRewayah(saved)
        // `setRewayah` announces the change itself when the font had to change with it.
        guard renderer == previousRenderer else { return }
        let key = "reader:savedRewayah.openingIn"
        let title = engine.translateLocalized(key, localizeDigits: true)
        let isMissing = title.isEmpty || title == key
        let fallback = engine.isLanguageRTL(language) ? "يُفتح برواية" : "Opening in"
        showToast(
            title: isMissing ? fallback : title,
            message: localizedShortRewayahLabel(saved)
        )
    }
}
