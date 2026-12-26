package com.bayaan.nativeapp.ui.mushaf

import androidx.lifecycle.viewModelScope
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.toAppModel
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/**
 * Switches between the 4 canonical 604-page renderers (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`).
 * Enforces Hafs-only gating via Rust `resolveMushafRenderer`.
 */
fun MushafViewModel.setRenderer(renderer: MushafRenderer) {
    val currentRewayah = _uiState.value.rewayah
    viewModelScope.launch {
        val resolution = repository.resolveMushafRenderer(renderer, currentRewayah)
        val resolvedRenderer = resolution.effectiveRenderer.toAppModel()
        if (resolution.hafsOnlyGated) {
            emitToast(
                i18nKey = "settings:mushafSettings.indopakHafsOnly",
                fallback = "IndoPak shows Hafs only. Choosing another rewayah switches the font to Madani 1421.",
                params = mapOf("font" to fontLabel()),
            )
            return@launch
        }
        _uiState.update {
            it.copy(
                renderer = resolvedRenderer,
                pageDataMap = emptyMap(),
            )
        }
        repository.updatePreferences { it.copy(mushafScript = resolvedRenderer.toMushafScript()) }
        reloadPages()
    }
}

/**
 * Switches between all 8 supported Rewayat. If currently on `dk_indopak` (Hafs-only),
 * automatically gates back to `dk_v2` via Rust `resolveMushafRenderer` and emits a notice toast.
 * A rewayah whose text cannot be read is not chosen: the one on screen stays.
 */
fun MushafViewModel.setRewayah(rewayah: RewayahId) {
    rewayahJob?.cancel()
    rewayahJob = viewModelScope.launch { switchRewayah(rewayah) }
}

/** [isForVerse]: the switch only serves to open a verse saved in that rewayah. */
internal suspend fun MushafViewModel.switchRewayah(rewayah: RewayahId, isForVerse: Boolean = false) {
    val before = _uiState.value
    // Hafs was only standing in for the saved rewayah: choosing it is a change, as it is now saved.
    val isKeepingHafs = fallbackFrom != null && rewayah == RewayahId.HAFS
    // A link's rewayah may be shown in a stand-in for the chosen font, which is not to be saved as the choice.
    val chosenRenderer = if (linkRewayah == null) {
        before.renderer
    } else {
        MushafRenderer.fromScript(repository.observePreferences().value.mushafScript)
    }
    val resolution = repository.resolveMushafRenderer(chosenRenderer, rewayah)
    val nextRenderer = if (resolution.hafsOnlyGated) MushafRenderer.DK_V2 else chosenRenderer
    if (rewayah != before.rewayah && repository.isHydrated.value) {
        val script = nextRenderer.effectiveFor(rewayah).toMushafScript()
        val page = orNull { repository.getMushafPage(before.currentPage, script, rewayah) }
        if (page == null || page.lines.isEmpty()) {
            emitToast(
                i18nKey = "settings:mushafSettings.fallback.title",
                fallback = "Couldn't load ${rewayah.shortLabel}",
                params = mapOf("rewayah" to shortLabel(rewayah)),
                subtitle = rewayahNotice("stillShowing", "Still showing {{rewayah}}.", before.rewayah),
            )
            return
        }
    }
    if (isForVerse) {
        emitToast(
            i18nKey = "reader:savedRewayah.opening",
            fallback = "Opening in ${rewayah.shortLabel}",
            params = mapOf("rewayah" to shortLabel(rewayah)),
        )
    } else if (resolution.hafsOnlyGated) {
        emitToast(
            i18nKey = "reader:savedRewayah.fontChanged",
            fallback = "IndoPak shows Hafs only, so the font is now Madani 1421.",
            params = mapOf("font" to fontLabel()),
        )
    } else if (resolution.usesDkFallback) {
        emitToast(
            i18nKey = "settings:mushafSettings.qcfOtherRewayat",
            fallback = "Mushaf 1440’s printed glyphs are Hafs. Other rewayat are shown in Madani 1421.",
            params = mapOf("font" to fontLabel()),
        )
    } else if (rewayah != before.rewayah || isKeepingHafs) {
        emitToast(
            i18nKey = "settings:mushafSettings.rewayahNotice.nowReading",
            fallback = "Now reading",
            subtitle = shortLabel(rewayah),
        )
    }
    fallbackFrom = null
    // Kept on screen until it is saved, when the saved rewayah counts again.
    if (linkRewayah != null) linkRewayah = rewayah
    _uiState.update {
        it.withoutSearchHighlight().copy(
            rewayah = rewayah,
            renderer = nextRenderer,
            pageDataMap = emptyMap(),
            verseEntriesByPage = emptyMap(),
            joinedHafsVerses = emptyMap(),
        )
    }
    reloadPages()
    repository.updatePreferences {
        it.copy(
            rewayah = rewayah,
            mushafScript = nextRenderer.toMushafScript(),
        )
    }
    linkRewayah = null
}

internal fun MushafViewModel.shortLabel(rewayah: RewayahId): String = repository.localizedString(
    "content",
    "rewayah.short.${rewayah.canonicalSlug}",
    if (_uiState.value.language.isRtl) rewayah.arabicName else rewayah.shortLabel,
)

/** The name of the font that stands in for one without the rewayah. */
internal fun MushafViewModel.fontLabel(): String =
    repository.localizedString("settings", "mushafSettings.fonts.dkV2.label", "Madani 1421")

internal fun MushafViewModel.rewayahNotice(key: String, fallback: String, shown: RewayahId): String = repository
    .localizedString("settings", "mushafSettings.rewayahNotice.$key", fallback)
    .replace("{{rewayah}}", shortLabel(shown))

/**
 * The saved rewayah cannot be read: Hafs is shown for this session, and the choice is kept for the
 * next one. A rewayah that was readable before is only missing this page.
 */
internal fun MushafViewModel.showHafsInstead(rewayah: RewayahId) {
    if (rewayah == RewayahId.HAFS || rewayah in readableRewayat || _uiState.value.rewayah != rewayah) return
    if (linkRewayah != null) linkRewayah = RewayahId.HAFS else fallbackFrom = rewayah
    _uiState.update {
        it.copy(
            rewayah = RewayahId.HAFS,
            pageDataMap = emptyMap(),
            verseEntriesByPage = emptyMap(),
            joinedHafsVerses = emptyMap(),
        )
    }
    emitToast(
        i18nKey = "settings:mushafSettings.fallback.title",
        fallback = "Couldn't load ${rewayah.shortLabel}",
        params = mapOf("rewayah" to shortLabel(rewayah)),
        subtitle = rewayahNotice("showingInstead", "Showing {{rewayah}} instead.", RewayahId.HAFS),
    )
    reloadPages()
}

/**
 * Maps internal Rust `FfiRendererResolution.fallbackReason` machine tokens
 * (`"dk_indopak_hafs_only"`, `"qcf_non_hafs_dk_fallback"`) strictly to canonical
 * localized i18n keys with human-readable fallback text — NEVER exposes raw tokens to users.
 */
internal fun mapRendererFallbackToast(
    fallbackReason: String?,
    hafsOnlyGated: Boolean,
    rewayah: RewayahId,
    fontName: String = "Madani 1421",
): MushafToastMessage = when {
    fallbackReason == "dk_indopak_hafs_only" || hafsOnlyGated -> MushafToastMessage(
        i18nKey = "reader:savedRewayah.fontChanged",
        fallback = "IndoPak shows Hafs only, so the font is now Madani 1421.",
        params = mapOf("font" to fontName),
    )
    fallbackReason == "qcf_non_hafs_dk_fallback" -> MushafToastMessage(
        i18nKey = "settings:mushafSettings.qcfOtherRewayat",
        fallback = "Mushaf 1440’s printed glyphs are Hafs. Other rewayat are shown in Madani 1421.",
        params = mapOf("font" to fontName),
    )
    else -> MushafToastMessage(
        i18nKey = "settings:mushafSettings.rewayahNotice.showingInstead",
        fallback = "Showing ${rewayah.shortLabel} instead.",
        params = mapOf("rewayah" to rewayah.shortLabel),
    )
}
