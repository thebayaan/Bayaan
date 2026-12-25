package com.bayaan.nativeapp.ui.browse

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.util.Locale

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SystemPlaylistHeader(
    title: String,
    description: String,
    subtitleText: String,
    canPlay: Boolean,
    onBack: () -> Unit,
    playPlaylist: (Int, Boolean) -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .background(colors.background)
            .statusBarsPadding(),
    ) {
        // Overlay auto-mirrored back button at top=10dp, start=15dp
        Box(
            modifier = Modifier
                .align(Alignment.TopStart)
                .padding(top = 10.dp, start = 15.dp)
                .size(38.dp)
                .clip(CircleShape)
                .clickable(
                    role = Role.Button,
                    onClickLabel = bayaanString("common:actions.back"),
                    onClick = onBack,
                ),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = A5FeatherIcons.ArrowLeft,
                contentDescription = bayaanString("common:actions.back"),
                tint = colors.text,
                modifier = Modifier.size(24.dp),
            )
        }

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 40.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            // Curated badge
            Surface(
                shape = RoundedCornerShape(16.dp),
                color = colors.textSecondary(0.10f),
            ) {
                Text(
                    text = bayaanString(
                        "collection:systemPlaylist.curatedBadge",
                        mapOf("appName" to "Bayaan"),
                    ).let { raw -> if (strings.isRtl) raw else raw.uppercase(Locale.getDefault()) },
                    style = type.style(11f, FontWeight.SemiBold, letterSpacing = 0.3.sp),
                    color = colors.textSecondary,
                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                )
            }

            Spacer(modifier = Modifier.height(16.dp))

            Text(
                text = title,
                style = type.style(24f, FontWeight.Bold, letterSpacing = (-0.5).sp),
                color = colors.text,
                textAlign = TextAlign.Center,
                modifier = Modifier.padding(horizontal = 20.dp),
            )

            Spacer(modifier = Modifier.height(8.dp))

            Text(
                text = description,
                style = type.style(14f, FontWeight.Normal, lineHeight = 20f),
                color = colors.textSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier.padding(horizontal = 30.dp),
            )

            Spacer(modifier = Modifier.height(12.dp))

            Text(
                text = subtitleText,
                style = type.style(12f, FontWeight.Medium),
                color = colors.textSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier.padding(horizontal = 20.dp),
            )

            Spacer(modifier = Modifier.height(30.dp))

            // Action row: empty start placeholder + end-aligned 42x42 rounded-12 Shuffle & Play
            // SystemPlaylistHeader.tsx:234-243: contentWrapper(16dp) + actionButtons(5dp) = 21dp horizontal, 5dp vertical
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 21.dp, vertical = 5.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Spacer(modifier = Modifier.weight(1f))

                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (canPlay) {
                        Surface(
                            onClick = { playPlaylist(0, true) },
                            shape = RoundedCornerShape(12.dp),
                            color = colors.textSecondary(0.08f),
                            modifier = Modifier.size(42.dp),
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                BayaanIconImage(
                                    icon = BayaanIcon.Shuffle,
                                    contentDescription = bayaanString("common:actions.shuffle"),
                                    tint = colors.text,
                                    modifier = Modifier.size(20.dp),
                                )
                            }
                        }
                    }

                    Surface(
                        onClick = { playPlaylist(0, false) },
                        enabled = canPlay,
                        shape = RoundedCornerShape(12.dp),
                        color = if (canPlay) colors.text else colors.text(0.25f),
                        modifier = Modifier.size(42.dp),
                    ) {
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                            Box(
                                modifier = Modifier
                                    .fillMaxSize()
                                    .padding(start = 4.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                BayaanIconImage(
                                    icon = BayaanIcon.Play,
                                    contentDescription = bayaanString("common:actions.play"),
                                    tint = colors.background,
                                    modifier = Modifier.size(16.dp),
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
