import BayaanCoreModels

extension ModelManagerState {
    /// What the intro sheet says after a failed download. `lastError` is the downloader's own English
    /// text, so it is never shown.
    func downloadErrorText(engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String? {
        guard let lastError, !lastError.isEmpty else { return nil }
        return RecitationL10n.identifyErrorMessage(.download, engine: engine, language: language)
    }
}
