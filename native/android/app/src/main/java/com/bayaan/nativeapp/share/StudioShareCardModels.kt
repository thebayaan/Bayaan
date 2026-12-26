package com.bayaan.nativeapp.share

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiStudioBasmallahPlan
import com.bayaan.core.ffi.FfiStudioCardColors
import com.bayaan.core.ffi.FfiStudioRewayahLabelPlan
import com.bayaan.core.ffi.FfiStudioShareCardPlan
import com.bayaan.core.ffi.FfiStudioSurahSectionPlan
import com.bayaan.core.ffi.FfiStudioVerseEntry
import com.bayaan.core.ffi.FfiStudioVerseTextRun
import com.bayaan.core.ffi.FfiStudioWatermarkPlan
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.RewayahId

// ── Inline Share Card Studio Models (`origin/develop` 2-Theme Dynamic-Height 1080px) ───────────

data class StudioCardColors(
    val mode: ShareThemeMode,
    val isDarkMode: Boolean,
    val background: Int,
    val text: Int,
    val secondary: Int,
    val divider: Int,
    val backgroundHex: String,
    val textHex: String,
    val secondaryHex: String,
    val dividerHex: String,
) {
    companion object {
        fun fromFfi(c: FfiStudioCardColors): StudioCardColors = StudioCardColors(
            mode = ShareThemeMode.fromFfi(c.mode),
            isDarkMode = c.isDarkMode,
            background = c.background.toInt(),
            text = c.text.toInt(),
            secondary = c.secondary.toInt(),
            divider = c.divider.toInt(),
            backgroundHex = c.backgroundHex,
            textHex = c.textHex,
            secondaryHex = c.secondaryHex,
            dividerHex = c.dividerHex,
        )
    }
}

data class StudioVerseEntry(
    val surahNumber: Int,
    val verseKey: String,
    val text: String,
    val basmallahText: String? = null,
) {
    fun toFfi(): FfiStudioVerseEntry = FfiStudioVerseEntry(
        surahNumber = surahNumber.coerceIn(1, 114).toUShort(),
        verseKey = verseKey,
        text = text,
        basmallahText = basmallahText,
    )
}

data class StudioVerseTextRun(
    val text: String,
    val letterSpacing: Float,
    val isAyahSpace: Boolean,
) {
    companion object {
        fun fromFfi(r: FfiStudioVerseTextRun): StudioVerseTextRun =
            StudioVerseTextRun(r.text, r.letterSpacing, r.isAyahSpace)
    }
}

data class StudioBasmallahPlan(
    val text: String,
    val fontSize: Float,
    val opentypeBasmFeature: Boolean,
    val rect: ShareRect,
) {
    companion object {
        fun fromFfi(b: FfiStudioBasmallahPlan): StudioBasmallahPlan = StudioBasmallahPlan(
            text = b.text,
            fontSize = b.fontSize,
            opentypeBasmFeature = b.opentypeBasmFeature,
            rect = ShareRect.fromFfi(b.rect),
        )
    }
}

data class StudioSurahSectionPlan(
    val surahNumber: Int,
    val verseKeys: List<String>,
    val dividerChar: String,
    val dividerFontSize: Float,
    val dividerRect: ShareRect,
    val qcfSurahChar: String,
    val nameFontSize: Float,
    val nameRect: ShareRect,
    val nameRecolorSrcIn: Boolean,
    val basmallah: StudioBasmallahPlan?,
    val verseText: String,
    val verseRuns: List<StudioVerseTextRun>,
    val verseFontSize: Float,
    val verseLineHeight: Float,
    val verseRect: ShareRect,
    val verseLines: List<ShareLineBreak>,
) {
    companion object {
        fun fromFfi(s: FfiStudioSurahSectionPlan): StudioSurahSectionPlan = StudioSurahSectionPlan(
            surahNumber = s.surahNumber.toInt(),
            verseKeys = s.verseKeys,
            dividerChar = s.dividerChar,
            dividerFontSize = s.dividerFontSize,
            dividerRect = ShareRect.fromFfi(s.dividerRect),
            qcfSurahChar = s.qcfSurahChar,
            nameFontSize = s.nameFontSize,
            nameRect = ShareRect.fromFfi(s.nameRect),
            nameRecolorSrcIn = s.nameRecolorSrcIn,
            basmallah = s.basmallah?.let(StudioBasmallahPlan::fromFfi),
            verseText = s.verseText,
            verseRuns = s.verseRuns.map(StudioVerseTextRun::fromFfi),
            verseFontSize = s.verseFontSize,
            verseLineHeight = s.verseLineHeight,
            verseRect = ShareRect.fromFfi(s.verseRect),
            verseLines = s.verseLines.map(ShareLineBreak::fromFfi),
        )
    }
}

data class StudioRewayahLabelPlan(
    val text: String,
    val fontSize: Float,
    val rect: ShareRect,
) {
    companion object {
        fun fromFfi(r: FfiStudioRewayahLabelPlan): StudioRewayahLabelPlan =
            StudioRewayahLabelPlan(r.text, r.fontSize, ShareRect.fromFfi(r.rect))
    }
}

data class StudioWatermarkPlan(
    val icon: ShareStarburstPlacement,
    val text: String,
    val textFontSize: Float,
    val textRect: ShareRect,
    val blockHeight: Float,
    val gap: Float,
) {
    companion object {
        fun fromFfi(w: FfiStudioWatermarkPlan): StudioWatermarkPlan = StudioWatermarkPlan(
            icon = ShareStarburstPlacement.fromFfi(w.icon),
            text = w.text,
            textFontSize = w.textFontSize,
            textRect = ShareRect.fromFfi(w.textRect),
            blockHeight = w.blockHeight,
            gap = w.gap,
        )
    }
}

data class StudioShareCardPlan(
    val width: Float,
    val totalHeight: Float,
    val padding: Float,
    val contentWidth: Float,
    val scale: Float,
    val isDarkMode: Boolean,
    val colors: StudioCardColors,
    val sections: List<StudioSurahSectionPlan>,
    val rewayahLabel: StudioRewayahLabelPlan?,
    val watermark: StudioWatermarkPlan?,
) {
    companion object {
        fun fromFfi(p: FfiStudioShareCardPlan): StudioShareCardPlan = StudioShareCardPlan(
            width = p.width,
            totalHeight = p.totalHeight,
            padding = p.padding,
            contentWidth = p.contentWidth,
            scale = p.scale,
            isDarkMode = p.isDarkMode,
            colors = StudioCardColors.fromFfi(p.colors),
            sections = p.sections.map(StudioSurahSectionPlan::fromFfi),
            rewayahLabel = p.rewayahLabel?.let(StudioRewayahLabelPlan::fromFfi),
            watermark = p.watermark?.let(StudioWatermarkPlan::fromFfi),
        )
    }
}

/** Input payload for the dynamic-height 1080px `origin/develop` Inline Share Card Studio. */
data class StudioShareCardInput(
    val verses: List<StudioVerseEntry>,
    val rewayah: RewayahId = RewayahId.HAFS,
    val rewayahShortLabel: String? = null,
    val translation: String? = null,
    val verseRefText: String,
    val linkRefText: String = verseRefText,
    val anchorKey: String? = verses.firstOrNull()?.verseKey,
    val linkSurah: Int = verses.firstOrNull()?.surahNumber ?: 1,
    val linkAyah: Int = parseAyahFromKey(verses.firstOrNull()?.verseKey),
    val digitalKhattFontFilename: String? = null,
) {
    val effectiveRewayahLabel: String?
        get() = rewayahShortLabel ?: if (rewayah == RewayahId.HAFS) null else rewayah.shortLabel

    companion object {
        private fun parseAyahFromKey(key: String?): Int =
            key?.split(':')?.getOrNull(1)?.toIntOrNull()?.coerceAtLeast(1) ?: 1

        /**
         * Converts a [ShareCardContent] into a [StudioShareCardInput] using Rust citation formatting.
         * Preserves every individual [StudioVerseEntry] when [ShareCardContent.verses] is populated.
         */
        fun fromContent(
            content: ShareCardContent,
            rewayah: RewayahId = RewayahId.HAFS,
            rewayahShortLabel: String? = null,
            planner: ShareCardPlanning = RustShareCardBridge,
            digitalKhattFontFilename: String? = null,
        ): StudioShareCardInput {
            val basmallah = if (content.surahNumber == 1 || content.surahNumber == 9) {
                null
            } else {
                content.basmallahText?.trim()?.takeIf { it.isNotEmpty() }
            }
            val verseEntries = if (content.verses.isNotEmpty()) {
                content.verses.mapIndexed { idx, entry ->
                    if (idx == 0 && entry.basmallahText.isNullOrBlank() && basmallah != null &&
                        entry.surahNumber != 1 && entry.surahNumber != 9
                    ) {
                        entry.copy(basmallahText = basmallah)
                    } else {
                        entry
                    }
                }
            } else {
                val verseKey = "${content.surahNumber}:${content.ayahStart}"
                listOf(
                    StudioVerseEntry(
                        surahNumber = content.surahNumber,
                        verseKey = verseKey,
                        text = content.arabicText,
                        basmallahText = basmallah,
                    ),
                )
            }
            val firstEntry = verseEntries.first()
            val lastEntry = verseEntries.last()
            val displayAyahStart = if (content.verses.isNotEmpty()) {
                parseAyahFromKey(firstEntry.verseKey)
            } else {
                content.ayahStart
            }
            val displayAyahEnd = if (content.verses.isNotEmpty()) {
                if (firstEntry.surahNumber == lastEntry.surahNumber) {
                    parseAyahFromKey(lastEntry.verseKey)
                } else {
                    displayAyahStart
                }
            } else {
                content.ayahEnd
            }
            val verseRef = planner.formatCitation(
                surahName = content.surahName,
                surahNumber = content.surahNumber,
                ayahStart = displayAyahStart,
                ayahEnd = displayAyahEnd,
            )
            val linkRef = planner.formatCitation(
                surahName = content.surahName,
                surahNumber = content.surahNumber,
                ayahStart = displayAyahStart,
                ayahEnd = displayAyahStart,
            )
            val joinedTranslation = content.translations
                .map { it.text.trim() }
                .filter { it.isNotEmpty() }
                .joinToString("\n")
                .takeIf { it.isNotEmpty() }
            return StudioShareCardInput(
                verses = verseEntries,
                rewayah = rewayah,
                rewayahShortLabel = rewayahShortLabel,
                translation = joinedTranslation,
                verseRefText = verseRef,
                linkRefText = linkRef,
                anchorKey = firstEntry.verseKey,
                linkSurah = firstEntry.surahNumber,
                linkAyah = displayAyahStart,
                digitalKhattFontFilename = digitalKhattFontFilename,
            )
        }

        /**
         * Off-main-thread hydration helper backed strictly by Rust [BayaanEngine]:
         * - Resolves localized Surah name (Arabic in RTL mode, English otherwise) so callers
         *   passing English fallback metadata never leak English Surah names in Arabic UI
         * - Hydrates rewayah-specific Basmallah when requested
         * - Reads every Hafs verse with its own ayah marker, exactly as the mushaf shows it
         * - Names and reads the verses of another rewayah in its own units (Hafs `2:255` is Warsh
         *   `2:253–254`, Hafs `2:200-201` is Warsh `2:199`), each with exactly its own words and
         *   marker, while links keep the Hafs location of the first shared word.
         */
        fun hydrateOffMain(
            content: ShareCardContent,
            rewayah: RewayahId,
            rewayahShortLabel: String?,
            includeBasmallah: Boolean,
            engine: BayaanEngine?,
            planner: ShareCardPlanning = RustShareCardBridge,
            preferArabicSurahName: Boolean? = null,
        ): Pair<ShareCardContent, StudioShareCardInput> {
            val isArabicUi = preferArabicSurahName
                ?: runCatching { engine?.currentLanguage() == FfiLanguageCode.AR }.getOrDefault(false)
            val resolvedSurahName = resolveLocalizedShareSurahName(
                surahNumber = content.surahNumber,
                rawSurahName = content.surahName,
                isArabicUi = isArabicUi,
                engine = engine,
            )
            val supportsBasm = content.surahNumber != 1 && content.surahNumber != 9
            val resolvedBasm = when {
                !includeBasmallah || !supportsBasm -> content.basmallahText
                !content.basmallahText.isNullOrBlank() -> content.basmallahText
                engine != null -> runCatching {
                    engine.getRewayahBasmalaText(
                        rewayah = rewayah.toFfiRewayah(),
                        surah = content.surahNumber.coerceIn(1, 114).toUShort(),
                    )
                }.getOrNull()?.trim()?.takeIf { it.isNotEmpty() }
                else -> null
            }

            val ffiRewayah = rewayah.toFfiRewayah()
            val hafsStartAyah = content.ayahStart.coerceAtLeast(1)
            val endAyah = content.ayahEnd.coerceAtLeast(hafsStartAyah)
            var hydratedVerses = content.verses
            var resolvedStartAyah = hafsStartAyah
            var resolvedEndAyah = endAyah
            // The web reader behind `app.thebayaan.com/quran/S/A` knows Hafs verses only, so a link
            // names the Hafs location of the first shared word, whatever numbering is displayed.
            var anchorKey = "${content.surahNumber}:$hafsStartAyah"
            var linkAyah = hafsStartAyah

            if (engine != null && content.verses.isEmpty()) {
                if (rewayah == RewayahId.HAFS) {
                    val entries = (hafsStartAyah..endAyah).mapIndexedNotNull { idx, ayah ->
                        val key = FfiVerseKey(content.surahNumber.coerceIn(1, 114).toUShort(), ayah.toUShort())
                        val text = runCatching { engine.getVerseShareText(ffiRewayah, key) }
                            .getOrNull()?.trim()?.takeIf { it.isNotEmpty() }
                            ?: if (endAyah == hafsStartAyah) content.arabicText.trim().takeIf { it.isNotEmpty() } else null
                        text?.let {
                            StudioVerseEntry(
                                surahNumber = content.surahNumber,
                                verseKey = "${content.surahNumber}:$ayah",
                                text = it,
                                basmallahText = if (idx == 0 && supportsBasm) resolvedBasm else null,
                            )
                        }
                    }
                    if (entries.isNotEmpty()) hydratedVerses = entries
                } else {
                    val shared = sharedRewayahVerses(
                        engine = engine,
                        rewayah = rewayah,
                        surahNumber = content.surahNumber,
                        hafsAyahs = hafsStartAyah..endAyah,
                        requestText = content.arabicText,
                    )
                    if (shared.isEmpty()) {
                        return unnumbered(
                            content = content.copy(surahName = resolvedSurahName, basmallahText = resolvedBasm),
                            rewayah = rewayah,
                            rewayahShortLabel = rewayahShortLabel,
                        )
                    }
                    hydratedVerses = shared.mapIndexed { idx, verse ->
                        StudioVerseEntry(
                            surahNumber = verse.surah,
                            verseKey = verse.key,
                            text = verse.text,
                            basmallahText = if (idx == 0 && supportsBasm) resolvedBasm else null,
                        )
                    }
                    resolvedStartAyah = shared.first().ayah
                    resolvedEndAyah = shared.last().ayah
                    anchorKey = shared.first().anchorKey
                    linkAyah = shared.first().anchorAyah
                }
            } else if (engine != null && rewayah != RewayahId.HAFS) {
                // Respect caller-provided verses, but update resolved ayah bounds if keys reflect rewayah units
                resolvedStartAyah = parseAyahFromKey(content.verses.first().verseKey)
                resolvedEndAyah = parseAyahFromKey(content.verses.last().verseKey)
            }

            val joinedArabic = if (hydratedVerses.size > 1) {
                hydratedVerses.joinToString(" ") { planner.addVerseMarker(it.text) }
            } else {
                hydratedVerses.firstOrNull()?.text ?: content.arabicText
            }
            val effectiveContent = content.copy(
                surahName = resolvedSurahName,
                ayahStart = resolvedStartAyah,
                ayahEnd = resolvedEndAyah,
                arabicText = joinedArabic,
                basmallahText = resolvedBasm,
                verses = hydratedVerses,
                rewayah = rewayah,
            )
            val baseInput = fromContent(
                content = effectiveContent,
                rewayah = rewayah,
                rewayahShortLabel = rewayahShortLabel,
                planner = planner,
            )
            val verseRef = planner.formatCitation(
                surahName = effectiveContent.surahName,
                surahNumber = effectiveContent.surahNumber,
                ayahStart = resolvedStartAyah,
                ayahEnd = resolvedEndAyah,
            )
            val linkRef = planner.formatCitation(
                surahName = effectiveContent.surahName,
                surahNumber = effectiveContent.surahNumber,
                ayahStart = resolvedStartAyah,
                ayahEnd = resolvedStartAyah,
            )
            val studioInput = baseInput.copy(
                verseRefText = verseRef,
                linkRefText = linkRef,
                anchorKey = anchorKey,
                linkSurah = content.surahNumber,
                linkAyah = linkAyah,
            )
            return effectiveContent to studioInput
        }

        /**
         * A selection whose verses cannot be named in [rewayah] yet (or at all: the Fatiha basmala
         * the Madani and Basri counts leave unnumbered). It has no verses and cites no number, so a
         * Hafs number is never shown under the rewayah's name.
         */
        fun unnumbered(
            content: ShareCardContent,
            rewayah: RewayahId,
            rewayahShortLabel: String?,
        ): Pair<ShareCardContent, StudioShareCardInput> =
            content.copy(arabicText = "", verses = emptyList(), rewayah = rewayah) to StudioShareCardInput(
                verses = emptyList(),
                rewayah = rewayah,
                rewayahShortLabel = rewayahShortLabel,
                verseRefText = content.surahName,
                anchorKey = null,
                linkSurah = content.surahNumber,
            )

        /**
         * The verses of [rewayah] to share for the Hafs verses [hafsAyahs]. When [requestText] ends
         * some of them with their own markers, only those: a long-pressed verse can be part of a
         * Hafs verse (Warsh 2:253 is the start of Hafs 2:255), which the ayah range cannot say.
         */
        private fun sharedRewayahVerses(
            engine: BayaanEngine,
            rewayah: RewayahId,
            surahNumber: Int,
            hafsAyahs: IntRange,
            requestText: String,
        ): List<RewayahVerse> = runCatching {
            val surah = surahNumber.coerceIn(1, 114)
            val surahUnits = engine.rewayahVerseUnitsForSurah(rewayah.toFfiRewayah(), surah.toUShort())
            val touched = RewayahVerseText.selectUnits(
                unitsBySurah = mapOf(surah to surahUnits),
                unitKeys = emptyList(),
                hafsKeys = hafsAyahs.map { "$surah:$it" },
            )
            val marked = RewayahVerseText.markedAyahs(requestText)
            val chosen = touched.filter { it.ayah.toInt() in marked }.ifEmpty { touched }
            val slots = mutableMapOf<String, List<RewayahWordSlot>>()
            chosen.map { unit ->
                RewayahVerseText.toVerse(unit, surahUnits) { hafsKey ->
                    slots.getOrPut(hafsKey) {
                        engine.mushafVerseWords(
                            script = FfiMushafScript.MADANI1421,
                            rewayah = rewayah.toFfiRewayah(),
                            verseKey = FfiVerseKey(surah.toUShort(), parseAyahFromKey(hafsKey).toUShort()),
                        ).map { RewayahWordSlot(it.id.toLong(), it.position.toInt(), it.text) }
                    }
                }
            }.takeIf { verses -> verses.all { it.text.isNotBlank() } }.orEmpty()
        }.getOrDefault(emptyList())
    }
}

internal fun resolveLocalizedShareSurahName(
    surahNumber: Int,
    rawSurahName: String,
    isArabicUi: Boolean,
    engine: BayaanEngine? = null,
): String {
    if (surahNumber !in 1..114) return rawSurahName
    val ffiMeta = engine?.let { runCatching { it.surah(surahNumber.toUShort()) }.getOrNull() }
    val cachedMeta = if (ffiMeta == null) RustQuranMetadata.surahById(surahNumber) else null
    val englishName = ffiMeta?.name ?: cachedMeta?.name
    val arabicName = ffiMeta?.nameArabic ?: cachedMeta?.nameArabic
    val trimmed = rawSurahName.trim()
    val isGenericFallback = trimmed.isEmpty() || trimmed.equals("Surah $surahNumber", ignoreCase = true)
    val matchesEnglishMeta = englishName != null && trimmed.equals(englishName, ignoreCase = true)
    return when {
        isArabicUi && !arabicName.isNullOrBlank() && (isGenericFallback || matchesEnglishMeta) -> arabicName
        !isArabicUi && !englishName.isNullOrBlank() && isGenericFallback -> englishName
        else -> rawSurahName
    }
}
