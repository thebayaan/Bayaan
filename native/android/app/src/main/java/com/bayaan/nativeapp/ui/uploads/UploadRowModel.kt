package com.bayaan.nativeapp.ui.uploads

import androidx.compose.runtime.Immutable
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.BayaanStrings

/** Pre-hydrated immutable upload row model built strictly off the main thread (`Dispatchers.IO`). */
@Immutable
internal data class ResolvedUploadRow(
    val upload: UserUpload,
    val surahName: String?,
    val reciterName: String?,
    val reciterArtworkUrl: String?,
    val isLoved: Boolean,
    val localizedRewayah: String?,
    val reciterLookupName: String? = null,
    val surah: SurahMeta? = null,
    val playbackRewayahId: String? = null,
)

internal fun formatUploadRowTitle(row: ResolvedUploadRow, strings: BayaanStrings): String {
    val upload = row.upload
    val surahNum = upload.surahNumber
    if (surahNum != null && !row.surahName.isNullOrBlank()) {
        return "${strings.formatNumber(surahNum)}. ${row.surahName}"
    }
    return upload.displayTitle(row.surahName)
}

/** `getDisplaySubtitle` of `uploads.tsx`: the reciter and "Untagged", else the file name. */
internal fun formatUploadRowSubtitle(
    reciterName: String?,
    uploadType: UploadType?,
    originalFilename: String,
    untaggedLabel: String,
): String = listOfNotNull(
    reciterName?.takeIf { it.isNotBlank() },
    untaggedLabel.takeIf { uploadType == null },
).joinToString(" · ")
    .ifEmpty { originalFilename.substringBeforeLast('.').ifBlank { originalFilename } }
