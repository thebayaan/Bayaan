package com.bayaan.nativeapp.ui.navigation

import android.util.Log
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.i18n.BayaanStrings
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext

/**
 * Switches the mushaf to the rewayah a link names, before the link's [page] opens
 * (`restoreSavedRewayah.ts`). It is saved like one chosen in Settings. A rewayah whose text cannot be
 * read is not taken: the active one stays. Returns what to tell the user, or null when nothing changed.
 */
internal suspend fun restoreLinkRewayah(
    repository: BayaanRepository,
    strings: BayaanStrings,
    rewayah: RewayahId?,
    page: Int,
): String? {
    val active = repository.observePreferences().value
    if (rewayah == null || rewayah == active.rewayah) return null
    fun label(of: RewayahId) = strings.get("content:rewayah.short.${of.canonicalSlug}", of.shortLabel)
    // Saving changes what the caller is keyed on, which must not cut this off halfway.
    return withContext(NonCancellable) {
        try {
            val renderer = MushafRenderer.fromScript(active.mushafScript)
            val isGated = repository.resolveMushafRenderer(renderer, rewayah).hafsOnlyGated
            val nextRenderer = if (isGated) MushafRenderer.DK_V2 else renderer
            // While the files are still being copied nothing can be read yet; the reader waits for them.
            if (repository.isHydrated.value) {
                val script = nextRenderer.effectiveFor(rewayah).toMushafScript()
                check(repository.getMushafPage(page, script, rewayah).lines.isNotEmpty()) { "no text of $rewayah" }
            }
            repository.updatePreferences {
                it.copy(rewayah = rewayah, mushafScript = nextRenderer.toMushafScript())
            }
            val opening = strings.format("reader:savedRewayah.opening", mapOf("rewayah" to label(rewayah)))
            if (isGated) {
                val font = strings.get("settings:mushafSettings.fonts.dkV2.label")
                opening + "\n" + strings.format("reader:savedRewayah.fontChanged", mapOf("font" to font))
            } else {
                opening
            }
        } catch (error: Exception) {
            Log.w("LinkRewayah", "Switching to the link's rewayah failed", error)
            strings.format("reader:savedRewayah.switchFailed", mapOf("rewayah" to label(rewayah))) + "\n" +
                strings.format("reader:savedRewayah.showingInstead", mapOf("rewayah" to label(active.rewayah)))
        }
    }
}
