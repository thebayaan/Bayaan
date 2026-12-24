package com.bayaan.nativeapp.ui.player.sheets

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.player.currentPlayerEngine
import com.bayaan.nativeapp.ui.reciters.ReciterPortrait
import com.bayaan.nativeapp.ui.reciters.reciterLocalizedName
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Says that the playing reciter has no verse timings and lists those who have (`FollowAlongSheet.tsx`).
 * [onOpenReciter] opens a reciter's profile; without it the list only informs.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun FollowAlongInfoSheet(
    onOpenReciter: ((String) -> Unit)?,
    onDismiss: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val type = Bayaan.type
    val engine = currentPlayerEngine()
    val reciters by produceState(emptyList<FfiCatalogReciter>(), engine, strings.isRtl) {
        if (engine == null) return@produceState
        value = withContext(Dispatchers.IO) {
            runCatching {
                engine.listRecitersSortedByName(arabic = strings.isRtl)
                    .filter { reciter -> reciter.rewayat.any { it.hasTimestamps } }
            }.getOrDefault(emptyList())
        }
    }
    PlayerModalSheet(
        onDismiss = onDismiss,
        title = strings.get("sheets:followAlong.title", fallback = "Follow Along"),
        showHeaderDivider = false,
    ) {
        Text(
            text = strings.get(
                "sheets:followAlong.description",
                fallback = "Verse-by-verse playback is not supported by the current reciter. " +
                    "Try one of these reciters instead:",
            ),
            style = type.style(14f, FontWeight.Medium),
            color = colors.textSecondary,
            modifier = Modifier.fillMaxWidth().padding(bottom = 12.dp),
        )
        LazyColumn(modifier = Modifier.fillMaxWidth().weight(1f, fill = false)) {
            items(reciters, key = { it.id }) { reciter ->
                val open = onOpenReciter?.let { action -> { action(reciter.id) } }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .then(
                            if (open != null) Modifier.clickable(role = Role.Button, onClick = open) else Modifier,
                        )
                        .padding(vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    ReciterPortrait(
                        imageUrl = reciter.imageUrl,
                        displayName = reciter.name,
                        reciterName = reciter.name,
                        shape = CircleShape,
                        iconSize = 20.dp,
                        modifier = Modifier.size(44.dp),
                    )
                    Text(
                        text = reciterLocalizedName(reciter, strings.isRtl),
                        style = type.style(15f, FontWeight.SemiBold),
                        color = colors.text,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                }
            }
        }
    }
}
