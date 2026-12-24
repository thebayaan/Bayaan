import BayaanCoreModels
import Foundation

extension MushafReaderStore {
    /// Sets one of the 4 canonical `origin/develop` renderers (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`),
    /// strictly enforcing Hafs-only gating on `dk_indopak` (`mushafSettingsStore.ts:354-356`).
    @discardableResult
    public func setRenderer(_ next: MushafRenderer) -> Bool {
        let resolution = dataSource?.resolveMushafRenderer(renderer: next, rewayah: rewayah)
            ?? engine.resolveMushafRenderer(renderer: next, rewayah: rewayah)
        if !resolution.isCompatible {
            let rewayahLabel = localizedShortRewayahLabel(rewayah)
            let isRTL = engine.isLanguageRTL(language)
            let indopakName = translatedOrFallback(
                "settings:mushafSettings.fonts.indopak.label",
                fallback: isRTL ? "الهندي الباكستاني" : "IndoPak"
            )
            let title = isRTL ? "\(indopakName) لحفص فقط" : "IndoPak is Hafs only"
            let message = translatedOrFallback(
                "settings:mushafSettings.hafsOnlyFont",
                params: [TranslationParam(key: "rewayah", value: rewayahLabel)],
                fallback: isRTL
                    ? "لحفص فقط. يفتقر هذا الخط إلى علامات تُستخدم في رواية \(rewayahLabel)."
                    : "Hafs only. This font lacks marks used by \(rewayahLabel)."
            )
            showToast(
                title: title,
                message: message,
                preset: .none
            )
            return false
        }
        let changed = renderer != resolution.effectiveRenderer || rendererResolution != resolution
        renderer = resolution.effectiveRenderer
        rendererResolution = resolution
        scriptOption = MushafScriptOption.from(renderer: resolution.effectiveRenderer)
        if changed {
            _ = try? engine.updateAppSettings(
                AppSettingsPatchModel(mushafScript: renderer.settingsScript)
            )
            invalidateRenderedCaches()
            currentPage = min(max(1, currentPage), totalPages)
            loadWindowAround(currentPage)
            if readingMode == .verseByVerse {
                refreshVerseByVerseItems(for: currentPage)
            }
        }
        return true
    }

    public func setScriptOption(_ option: MushafScriptOption) {
        let nextRenderer = option.renderer
        let resolution = dataSource?.resolveMushafRenderer(renderer: nextRenderer, rewayah: rewayah)
            ?? engine.resolveMushafRenderer(renderer: nextRenderer, rewayah: rewayah)
        if !resolution.isCompatible {
            let rewayahLabel = localizedShortRewayahLabel(rewayah)
            let isRTL = engine.isLanguageRTL(language)
            let indopakName = translatedOrFallback(
                "settings:mushafSettings.fonts.indopak.label",
                fallback: isRTL ? "الهندي الباكستاني" : "IndoPak"
            )
            let title = isRTL ? "\(indopakName) لحفص فقط" : "IndoPak is Hafs only"
            let message = translatedOrFallback(
                "settings:mushafSettings.hafsOnlyFont",
                params: [TranslationParam(key: "rewayah", value: rewayahLabel)],
                fallback: isRTL
                    ? "لحفص فقط. يفتقر هذا الخط إلى علامات تُستخدم في رواية \(rewayahLabel)."
                    : "Hafs only. This font lacks marks used by \(rewayahLabel)."
            )
            showToast(
                title: title,
                message: message,
                preset: .none
            )
            return
        }
        let changed = scriptOption != option || renderer != resolution.effectiveRenderer
        renderer = resolution.effectiveRenderer
        rendererResolution = resolution
        scriptOption = option
        if changed {
            _ = try? engine.updateAppSettings(
                AppSettingsPatchModel(mushafScript: renderer.settingsScript)
            )
            invalidateRenderedCaches()
            currentPage = min(max(1, currentPage), totalPages)
            loadWindowAround(currentPage)
            if readingMode == .verseByVerse {
                refreshVerseByVerseItems(for: currentPage)
            }
        }
    }

    public func setRewayah(_ next: RewayahId) {
        guard rewayah != next else { return }
        switchRewayah(to: next, save: true)
    }

    /// A rewayah picked by the reader, with the message RN shows (`chooseMushafRewayah`,
    /// `components/sheets/rewayahSelection.ts`). `setRewayah` also follows changes made on other screens,
    /// so it says nothing by itself.
    public func chooseRewayah(_ next: RewayahId) {
        if rewayah == next {
            // Tapping the Hafs shown after a fallback keeps it.
            guard next == .hafs, rewayahFallbackFrom != nil else { return }
            clearRewayahFallback()
        } else {
            let previousToast = activeToast?.id
            setRewayah(next)
            // `setRewayah` already explained a font change.
            guard activeToast?.id == previousToast else { return }
        }
        showToast(
            title: translatedOrFallback(
                "settings:mushafSettings.rewayahNotice.nowReading",
                fallback: engine.isLanguageRTL(language) ? "الرواية الحالية" : "Now reading"
            ),
            message: localizedShortRewayahLabel(next)
        )
    }

    /// The player maps its verse labels and units to the rewayah on screen.
    func followShownRewayah() {
        if player.displayedMushafRewayah != rewayah {
            player.displayedMushafRewayah = rewayah
        }
    }

    private func switchRewayah(to next: RewayahId, save: Bool) {
        let prevRenderer = renderer
        let resolution = dataSource?.resolveMushafRenderer(renderer: prevRenderer, rewayah: next)
            ?? engine.resolveMushafRenderer(renderer: prevRenderer, rewayah: next)

        rewayah = next
        missingTextRewayah = nil
        renderer = resolution.effectiveRenderer
        rendererResolution = resolution
        scriptOption = MushafScriptOption.from(renderer: resolution.effectiveRenderer)
        if next != .hafs {
            rewayahFallbackFrom = nil
        }
        followShownRewayah()

        if resolution.hafsOnlyGated && prevRenderer == .dkIndopak {
            _ = try? engine.updateAppSettings(
                AppSettingsPatchModel(mushafScript: renderer.settingsScript, rewayah: next)
            )
            let isRTL = engine.isLanguageRTL(language)
            let nextRewayahLabel = localizedShortRewayahLabel(next)
            let madani1421Label = translatedOrFallback(
                "settings:mushafSettings.fonts.dkV2.label",
                fallback: isRTL ? "المدني 1421" : "Madani 1421"
            )
            let title = translatedOrFallback(
                "reader:savedRewayah.opening",
                params: [TranslationParam(key: "rewayah", value: nextRewayahLabel)],
                fallback: isRTL ? "يُفتح برواية \(nextRewayahLabel)" : "Opening in \(nextRewayahLabel)"
            )
            let message = translatedOrFallback(
                "reader:savedRewayah.fontChanged",
                params: [TranslationParam(key: "font", value: madani1421Label)],
                fallback: isRTL
                    ? "الخط الهندي الباكستاني يعرض رواية حفص فقط، لذا أصبح الخط \(madani1421Label)."
                    : "IndoPak shows Hafs only, so the font is now \(madani1421Label)."
            )
            showToast(
                title: title,
                message: message,
                preset: .none
            )
        } else if save {
            _ = try? engine.updateAppSettings(AppSettingsPatchModel(rewayah: next))
        }

        invalidateRenderedCaches()
        loadWindowAround(currentPage)
        if readingMode == .verseByVerse {
            refreshVerseByVerseItems(for: currentPage)
        }
    }

    /// Records a startup rewayah load failure falling back to Hafs (`rewayahFallbackNotice.ts` 1:1).
    /// Hafs is only shown: the saved rewayah is tried again the next time.
    public func recordRewayahStartupFallback(from failedRewayah: RewayahId) {
        rewayahFallbackFrom = failedRewayah
        if rewayah != .hafs {
            switchRewayah(to: .hafs, save: false)
        }
        let fromLabel = localizedShortRewayahLabel(failedRewayah)
        let hafsLabel = localizedShortRewayahLabel(.hafs)
        let isRTL = engine.isLanguageRTL(language)
        let title = translatedOrFallback(
            "settings:mushafSettings.fallback.title",
            params: [TranslationParam(key: "rewayah", value: fromLabel)],
            fallback: isRTL ? "تعذّر تحميل رواية \(fromLabel)" : "Couldn't load \(fromLabel)"
        )
        let message = translatedOrFallback(
            "settings:mushafSettings.rewayahNotice.showingInstead",
            params: [TranslationParam(key: "rewayah", value: hafsLabel)],
            fallback: isRTL ? "تُعرض رواية \(hafsLabel) بدلًا منها." : "Showing \(hafsLabel) instead."
        )
        showToast(title: title, message: message, preset: .error)
    }

    /// Ends a fallback: only now does Hafs replace the saved rewayah. Trying again saves it anew.
    public func clearRewayahFallback() {
        guard rewayahFallbackFrom != nil else { return }
        rewayahFallbackFrom = nil
        _ = try? engine.updateAppSettings(AppSettingsPatchModel(rewayah: .hafs))
    }

    /// Observes playing track rewayah transitions (`usePlayingRewayahObserver.ts:25-49` 1:1).
    /// Suppresses cold-start first observation; announces every subsequent `(rewayah, isFallback)` change.
    public func observePlayingTrackRewayah(resolvedRewayah: RewayahId?, isFallbackToHafs: Bool) {
        guard let resolved = resolvedRewayah else {
            lastAnnouncedPlayingRewayahKey = nil
            return
        }
        let key = "\(resolved.rawValue)|\(isFallbackToHafs ? "fb" : "ok")"
        if lastAnnouncedPlayingRewayahKey == nil {
            lastAnnouncedPlayingRewayahKey = key
            return
        }
        guard lastAnnouncedPlayingRewayahKey != key else { return }
        lastAnnouncedPlayingRewayahKey = key
        let isRTL = engine.isLanguageRTL(language)
        if isFallbackToHafs {
            let title = translatedOrFallback(
                "content:toasts.showingInHafs",
                fallback: isRTL ? "العرض برواية حفص" : "Showing in Hafs"
            )
            showToast(title: title, message: nil, preset: .info)
        } else {
            let title = translatedOrFallback(
                "content:toasts.nowReading",
                fallback: isRTL ? "الرواية الحالية" : "Now reading"
            )
            showToast(title: title, message: localizedShortRewayahLabel(resolved), preset: .info)
        }
    }
}
