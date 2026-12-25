package com.bayaan.nativeapp.ui.reciters

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * Top navigation row matching `develop-ref/components/reciter-profile/components/NavigationButtons/index.tsx`
 * (`A5B-V03`): auto-mirrored `24dp` `arrow-left` on start; `20dp` Feather `share` + `16dp` gap +
 * `20dp` Feather `search` on trailing end.
 */
@Composable
internal fun ReciterProfileTopBar(
    onBack: () -> Unit,
    onShare: () -> Unit,
    onToggleSearch: () -> Unit,
    modifier: Modifier = Modifier,
    title: String? = null,
    titleAlpha: () -> Float = { 0f },
    /** RN's phone page: icons and title at the very top, and the tabs right below them once pinned. */
    isPhone: Boolean = false,
) {
    val colors = Bayaan.colors
    val isTitleShown by remember(titleAlpha) { derivedStateOf { titleAlpha() > 0f } }
    Row(
        modifier = modifier
            .fillMaxWidth()
            .background(colors.background)
            .then(
                if (isPhone) {
                    Modifier.heightIn(min = PHONE_BAR_HEIGHT).padding(horizontal = 7.dp)
                } else {
                    Modifier.padding(horizontal = 7.dp, vertical = 6.dp)
                },
            ),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = if (isPhone) Alignment.Top else Alignment.CenterVertically,
    ) {
        // On a phone the icons are centred on the title's usual line, which begins at the very top.
        IconButton(onClick = onBack, modifier = Modifier.offset(y = if (isPhone) (-7).dp else 0.dp).size(40.dp)) {
            Icon(
                imageVector = A5FeatherIcons.ArrowLeft,
                contentDescription = bayaanString("common:actions.back"),
                tint = colors.text,
                modifier = Modifier.size(24.dp),
            )
        }
        if (title != null) {
            Text(
                text = title,
                style = Bayaan.type.style(if (isPhone) 18f else 16f, FontWeight.Bold),
                color = colors.text,
                textAlign = TextAlign.Center,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier
                    .weight(1f)
                    .padding(start = 8.dp, end = 8.dp, bottom = if (isPhone) 15.dp else 0.dp)
                    .graphicsLayer { alpha = titleAlpha() }
                    // Not read out while it cannot be seen.
                    .then(
                        if (!isTitleShown) {
                            Modifier.clearAndSetSemantics {}
                        } else {
                            Modifier.testTag("reciter_profile_top_title")
                        },
                    ),
            )
        }
        Row(
            horizontalArrangement = Arrangement.spacedBy(2.dp),
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.offset(y = if (isPhone) (-4).dp else 0.dp).padding(end = 1.dp),
        ) {
            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .clickable(
                        role = Role.Button,
                        onClickLabel = bayaanString("common:actions.share"),
                        onClick = onShare,
                    ),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = A5FeatherIcons.Share,
                    contentDescription = bayaanString("common:actions.share"),
                    tint = colors.text,
                    modifier = Modifier.size(20.dp),
                )
            }
            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .clickable(
                        role = Role.Button,
                        onClickLabel = bayaanString("common:actions.search"),
                        onClick = onToggleSearch,
                    )
                    .testTag("reciter_profile_search_button"),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = A5FeatherIcons.Search,
                    contentDescription = bayaanString("common:actions.search"),
                    tint = colors.text,
                    modifier = Modifier.size(20.dp),
                )
            }
        }
    }
}

/** One line of the title and the 15 below it (`StickyHeader`). */
private val PHONE_BAR_HEIGHT = 40.dp
