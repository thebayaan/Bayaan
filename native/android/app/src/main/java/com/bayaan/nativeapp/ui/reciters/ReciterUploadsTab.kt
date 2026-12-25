package com.bayaan.nativeapp.ui.reciters

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiUploadRecordingType
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadCategory
import com.bayaan.core.models.RecitationStyle
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.surahs.NowPlayingBars
import com.bayaan.nativeapp.ui.surahs.SurahGlyphMap
import com.bayaan.nativeapp.ui.surahs.activeSurahTitleStyle
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.io.File

/**
 * Tab 0 (`My Uploads`) matching `develop-ref/components/reciter-profile/components/UploadsTabContent.tsx`
 * & `UploadCard.tsx` (`m-01`): Card + List modes, active `NowPlayingBars`, `rewayah · style · duration`
 * metadata subtitle, verse/recordingType/category tag chips, and `•••` / long-press options.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun UploadsTabSection(
    uploads: List<FfiUserUpload>,
    surahsById: Map<Int, SurahMeta>,
    palettesBySurah: Map<Int, List<String>>,
    isListView: Boolean,
    cardColumns: Int,
    horizontalPadding: Dp,
    currentUploadId: String?,
    isActivelyPlaying: Boolean,
    engine: BayaanEngine?,
    onPlayUpload: (FfiUserUpload) -> Unit,
    onShowUploadOptions: (FfiUserUpload) -> Unit,
    onRequestImportUpload: (() -> Unit)?,
    isImportingUpload: Boolean = false,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val haptics = LocalHapticFeedback.current
    val glyphFont = rememberSurahNamesGlyphFontFamily()

    fun formatUploadSubtitle(upload: FfiUserUpload): String {
        val parts = mutableListOf<String>()
        if (upload.surahNumber == null && upload.title.isNullOrBlank()) {
            parts += strings.get("player:uploads.untagged")
        } else {
            upload.rewayah?.takeIf { it.isNotBlank() }?.let { raw ->
                parts += localizedRewayahShortName(raw, null, raw, engine, strings)
            }
            upload.style?.takeIf { it.isNotBlank() }?.let { rawStyle ->
                val locStyle = localizedRecitationStyle(RecitationStyle.UNKNOWN, rawStyle, strings)
                    ?: rawStyle.replaceFirstChar { it.uppercaseChar() }
                parts += locStyle
            }
        }
        upload.durationMs?.takeIf { it > 0uL }?.let { ms ->
            val totalSecs = ms.toLong() / 1000L
            val mins = totalSecs / 60L
            val secs = totalSecs % 60L
            val minStr = strings.formatNumber(mins)
            val secStr = if (secs < 10L) {
                strings.formatNumber(0L) + strings.formatNumber(secs)
            } else {
                strings.formatNumber(secs)
            }
            parts += "$minStr:$secStr"
        }
        return parts.joinToString(" · ")
    }

    fun buildUploadTags(upload: FfiUserUpload): List<String> = buildList {
        if (upload.startVerse != null) {
            val s = upload.startVerse!!.toInt()
            val e = upload.endVerse?.toInt()
            add(
                if (e != null) {
                    "${strings.formatNumber(s)}-${strings.formatNumber(e)}"
                } else {
                    strings.format("player:queue.verseShort", mapOf("verse" to strings.formatNumber(s)))
                },
            )
        }
        when (upload.recordingType) {
            FfiUploadRecordingType.SALAH -> add(strings.get("player:uploads.recordingType.salah"))
            FfiUploadRecordingType.STUDIO -> add(strings.get("player:uploads.recordingType.studio"))
            null -> Unit
        }
        when (upload.category) {
            FfiUserUploadCategory.DUA -> add(strings.get("collection:uploadsScreen.category.dua"))
            FfiUserUploadCategory.LECTURE -> add(strings.get("collection:uploadsScreen.category.lecture"))
            FfiUserUploadCategory.TAFSIR -> add(strings.get("collection:uploadsScreen.category.tafsir"))
            FfiUserUploadCategory.OTHER -> add(strings.get("collection:uploadsScreen.category.other"))
            null -> Unit
        }
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = horizontalPadding, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        val addButton: @Composable () -> Unit = {
            if (onRequestImportUpload != null) {
                Surface(
                    onClick = onRequestImportUpload,
                    enabled = !isImportingUpload,
                    shape = RoundedCornerShape(12.dp),
                    color = colors.text(0.06f),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.Center,
                    ) {
                        if (isImportingUpload) {
                            CircularProgressIndicator(
                                color = colors.textSecondary,
                                strokeWidth = 2.dp,
                                modifier = Modifier.size(16.dp),
                            )
                        } else {
                            BayaanIconImage(
                                icon = BayaanIcon.Plus,
                                contentDescription = null,
                                tint = colors.textSecondary,
                                modifier = Modifier.size(16.dp),
                            )
                        }
                        Spacer(modifier = Modifier.width(8.dp))
                        Text(
                            text = bayaanString("player:uploads.addRecitation"),
                            style = type.style(13f, FontWeight.SemiBold),
                            color = colors.textSecondary,
                        )
                    }
                }
            }
        }
        if (uploads.isNotEmpty()) addButton()

        if (uploads.isEmpty()) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 40.dp, horizontal = 20.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Icon(
                    imageVector = A5FeatherIcons.Mic,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(40.dp),
                )
                Text(
                    text = bayaanString("player:uploads.emptyTitle"),
                    style = type.style(16f, FontWeight.Bold),
                    color = colors.text,
                )
                Text(
                    text = bayaanString("player:uploads.emptySubtitle"),
                    style = type.style(13f, FontWeight.Medium),
                    color = colors.textSecondary,
                    textAlign = TextAlign.Center,
                )
                Spacer(modifier = Modifier.height(8.dp))
                addButton()
            }
        } else if (!isListView) {
            // Card View matching UploadCard.tsx (m-01)
            val cols = cardColumns.coerceAtLeast(2)
            uploads.chunked(cols).forEach { rowUploads ->
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    for (c in 0 until cols) {
                        val upload = rowUploads.getOrNull(c)
                        if (upload != null) {
                            val surah = upload.surahNumber?.toInt()?.let { surahsById[it] }
                            val primaryTitle = uploadDisplayTitle(upload, surah, strings.isRtl)
                            val subtitle = formatUploadSubtitle(upload)
                            val tags = buildUploadTags(upload)
                            val isCurrent = currentUploadId == upload.id
                            val cardShape = RoundedCornerShape(12.dp)
                            val titleStyle = type.style(12f, FontWeight.Bold)
                            val activeTitleStyle = remember(titleStyle, surah?.id) {
                                activeSurahTitleStyle(titleStyle, surah?.id ?: 1)
                            }
                            val gradient = Brush.linearGradient(
                                listOf(
                                    colors.textSecondary.copy(alpha = 0.08f),
                                    colors.textSecondary.copy(alpha = 0.03f),
                                ),
                            )

                            Box(
                                modifier = Modifier
                                    .weight(1f)
                                    .heightIn(min = 130.dp)
                                    .clip(cardShape)
                                    .background(gradient)
                                    .combinedClickable(
                                        onClick = { onPlayUpload(upload) },
                                        onLongClick = {
                                            haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                            onShowUploadOptions(upload)
                                        },
                                    )
                                    .padding(10.dp),
                            ) {
                                Column(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.spacedBy(4.dp),
                                ) {
                                    Icon(
                                        imageVector = A5FeatherIcons.Music,
                                        contentDescription = null,
                                        tint = colors.textSecondary,
                                        modifier = Modifier.size(22.dp),
                                    )
                                    Text(
                                        text = primaryTitle,
                                        style = if (isCurrent) activeTitleStyle else titleStyle,
                                        color = if (isCurrent) Color.Unspecified else colors.text,
                                        textAlign = TextAlign.Center,
                                        maxLines = 2,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    val glyph = surah?.let { SurahGlyphMap.glyphFor(it.id) }.orEmpty()
                                    if (glyph.isNotEmpty()) {
                                        Text(
                                            text = glyph,
                                            fontFamily = glyphFont,
                                            fontSize = 14.sp,
                                            color = colors.textSecondary,
                                            maxLines = 1,
                                        )
                                    } else if (subtitle.isNotBlank()) {
                                        Text(
                                            text = subtitle,
                                            style = type.style(9f, FontWeight.Medium),
                                            color = colors.textSecondary,
                                            textAlign = TextAlign.Center,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                    }
                                    if (tags.isNotEmpty()) {
                                        Row(
                                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                        ) {
                                            tags.take(2).forEach { tag ->
                                                Box(
                                                    modifier = Modifier
                                                        .clip(RoundedCornerShape(4.dp))
                                                        .background(colors.text(0.06f))
                                                        .padding(horizontal = 5.dp, vertical = 2.dp),
                                                ) {
                                                    Text(
                                                        text = tag,
                                                        style = type.style(8f, FontWeight.SemiBold),
                                                        color = colors.textSecondary,
                                                        maxLines = 1,
                                                    )
                                                }
                                            }
                                        }
                                    }
                                }
                                if (isCurrent) {
                                    Box(
                                        modifier = Modifier
                                            .align(Alignment.BottomEnd)
                                            .padding(2.dp),
                                    ) {
                                        NowPlayingBars(
                                            isPlaying = isActivelyPlaying,
                                            paletteHexColors = surah?.let { palettesBySurah[it.id] }.orEmpty(),
                                        )
                                    }
                                }
                            }
                        } else {
                            Spacer(modifier = Modifier.weight(1f))
                        }
                    }
                }
            }
        } else {
            // List View matching UploadsTabContent.tsx (m-01)
            uploads.forEach { upload ->
                val surah = upload.surahNumber?.toInt()?.let { surahsById[it] }
                val primaryTitle = when {
                    surah != null -> "${bayaanNumber(surah.id)}. ${surahDisplayName(surah, strings.isRtl)}"
                    !upload.title.isNullOrBlank() -> upload.title!!
                    else -> File(upload.originalFilename).nameWithoutExtension
                }
                val subtitle = formatUploadSubtitle(upload)
                val tags = buildUploadTags(upload)
                val isCurrent = currentUploadId == upload.id
                val titleStyle = type.style(13f, FontWeight.Bold)
                val activeTitleStyle = remember(titleStyle, surah?.id) {
                    activeSurahTitleStyle(titleStyle, surah?.id ?: 1)
                }
                val moreOptionsLabel = bayaanString("home:surahItem.moreOptions")

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(
                        modifier = Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(10.dp))
                            .combinedClickable(
                                onClick = { onPlayUpload(upload) },
                                onLongClick = {
                                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                    onShowUploadOptions(upload)
                                },
                            )
                            .padding(vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Box(
                            modifier = Modifier
                                .size(40.dp)
                                .clip(RoundedCornerShape(10.dp))
                                .background(colors.text(0.06f)),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(
                                imageVector = A5FeatherIcons.Music,
                                contentDescription = null,
                                tint = colors.textSecondary,
                                modifier = Modifier.size(16.dp),
                            )
                        }
                        Column(modifier = Modifier.weight(1f)) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                Text(
                                    text = primaryTitle,
                                    style = if (isCurrent) activeTitleStyle else titleStyle,
                                    color = if (isCurrent) Color.Unspecified else colors.text,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f, fill = false),
                                )
                                tags.take(2).forEach { tag ->
                                    Box(
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(4.dp))
                                            .background(colors.text(0.06f))
                                            .padding(horizontal = 6.dp, vertical = 1.dp),
                                    ) {
                                        Text(
                                            text = tag,
                                            style = type.style(9f, FontWeight.SemiBold),
                                            color = colors.textSecondary,
                                            maxLines = 1,
                                        )
                                    }
                                }
                            }
                            if (subtitle.isNotBlank()) {
                                Text(
                                    text = subtitle,
                                    style = type.style(11f, FontWeight.Medium),
                                    color = colors.textSecondary,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.padding(top = 1.dp),
                                )
                            }
                        }
                    }

                    Box(
                        modifier = Modifier
                            .width(50.dp)
                            .height(40.dp)
                            .clip(CircleShape)
                            .clickable(
                                role = Role.Button,
                                onClickLabel = moreOptionsLabel,
                                onClick = { onShowUploadOptions(upload) },
                            )
                            // Named on the button: the playing bars that replace the icon have no text.
                            .semantics { contentDescription = moreOptionsLabel },
                        contentAlignment = Alignment.Center,
                    ) {
                        if (isCurrent) {
                            NowPlayingBars(
                                isPlaying = isActivelyPlaying,
                                paletteHexColors = surah?.let { palettesBySurah[it.id] }.orEmpty(),
                                modifier = Modifier.testTag("upload_now_playing"),
                            )
                        } else {
                            Icon(
                                imageVector = A5FeatherIcons.MoreHorizontal,
                                contentDescription = null,
                                tint = colors.text,
                                modifier = Modifier.size(16.dp),
                            )
                        }
                    }
                }
            }
        }
    }
}
