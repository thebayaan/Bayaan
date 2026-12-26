package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * Active Surah audio transfer card backed by Rust `DownloadCoordinator` & `BayaanDownloadExecutor`
 * with interactive Pause / Resume / Retry / Cancel buttons.
 */
@Composable
fun ActiveDownloadTaskCard(
    task: ActiveSurahDownloadTask,
    onPause: () -> Unit,
    onResume: () -> Unit,
    onCancel: () -> Unit,
    modifier: Modifier = Modifier,
    isOffline: Boolean = false,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val shape = RoundedCornerShape(14.dp)
    val accent = CollectionCategoryId.DOWNLOADS.tintColor

    val statusText = when (task.state) {
        DownloadState.PENDING -> if (isOffline) {
            strings.get("common:status.offline", "You're offline")
        } else {
            strings.get("common:status.loading", "Loading…")
        }
        DownloadState.DOWNLOADING, DownloadState.VERIFYING -> strings.format(
            key = "sheets:options.downloading",
            params = mapOf("percent" to strings.formatNumber(task.percent)),
            fallback = "${strings.formatNumber(task.percent)}%",
        )
        DownloadState.PAUSED -> strings.get("player:reciterProfile.downloadAll.stoppedTitle", "Download Stopped")
        DownloadState.FAILED -> strings.get(
            if (isOffline) "sheets:options.downloadOfflineHint" else "sheets:options.downloadFailedHint",
        )
        DownloadState.COMPLETED -> strings.get("common:status.downloaded", "Downloaded")
        DownloadState.CANCELLED -> strings.get("sheets:playlistContext.partialTitle", "Download Incomplete")
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 5.dp)
            .clip(shape)
            .background(colors.text(0.04f), shape)
            .border(1.dp, colors.text(0.08f), shape)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                Text(
                    text = task.title,
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                    color = colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                val secondLine = listOf(task.subtitle, statusText)
                    .filter { it.isNotBlank() }
                    .joinToString(" • ")
                Text(
                    text = secondLine,
                    style = Bayaan.type.style(12f, FontWeight.Normal),
                    color = if (task.state == DownloadState.FAILED) colors.error else colors.textSecondary,
                    // The failure hint is a sentence.
                    maxLines = if (task.state == DownloadState.FAILED) 3 else 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }

            // Pause / Resume / Retry action button
            when (task.state) {
                DownloadState.PENDING, DownloadState.DOWNLOADING, DownloadState.VERIFYING -> {
                    DownloadActionIconButton(
                        contentDescription = strings.get("common:actions.pause", "Pause"),
                        onClick = onPause,
                    ) {
                        BayaanIconImage(
                            icon = BayaanIcon.Pause,
                            contentDescription = null,
                            tint = colors.text,
                            modifier = Modifier.size(16.dp),
                        )
                    }
                }

                DownloadState.PAUSED -> {
                    DownloadActionIconButton(
                        contentDescription = strings.get("player:adhkar.resume", "Resume"),
                        onClick = onResume,
                    ) {
                        BayaanIconImage(
                            icon = BayaanIcon.Play,
                            contentDescription = null,
                            tint = accent,
                            modifier = Modifier.size(15.dp),
                        )
                    }
                }

                DownloadState.FAILED -> {
                    DownloadActionIconButton(
                        contentDescription = strings.get("common:actions.retry", "Retry"),
                        onClick = onResume,
                    ) {
                        Icon(
                            imageVector = Icons.Filled.Refresh,
                            contentDescription = null,
                            tint = accent,
                            modifier = Modifier.size(17.dp),
                        )
                    }
                }

                else -> Unit
            }

            // Cancel button
            DownloadActionIconButton(
                contentDescription = strings.get("common:actions.cancel", "Cancel"),
                onClick = onCancel,
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Close,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(16.dp),
                )
            }
        }

        if (task.state == DownloadState.PENDING && task.bytesTotal == null) {
            LinearProgressIndicator(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(4.dp)
                    .clip(RoundedCornerShape(2.dp)),
                color = accent,
                trackColor = colors.text(0.08f),
                strokeCap = StrokeCap.Round,
            )
        } else {
            val fillColor = if (task.state == DownloadState.FAILED) colors.error else accent
            val clampedProgress = task.progress.coerceIn(0f, 1f)
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(4.dp)
                    .clip(RoundedCornerShape(2.dp))
                    .background(colors.text(0.08f)),
            ) {
                if (clampedProgress > 0f) {
                    Box(
                        modifier = Modifier
                            .fillMaxHeight()
                            .fillMaxWidth(clampedProgress)
                            .clip(RoundedCornerShape(2.dp))
                            .background(fillColor),
                    )
                }
            }
        }
    }
}

@Composable
private fun DownloadActionIconButton(
    contentDescription: String,
    onClick: () -> Unit,
    icon: @Composable () -> Unit,
) {
    val colors = Bayaan.colors
    Box(
        modifier = Modifier
            .size(34.dp)
            .clip(RoundedCornerShape(9.dp))
            .background(colors.text(0.06f))
            .semantics { this.contentDescription = contentDescription }
            .clickable(role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        icon()
    }
}
