package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil.compose.SubcomposeAsyncImage
import com.bayaan.nativeapp.ui.reciters.LocalReciterSyncImageLoad
import com.bayaan.nativeapp.ui.reciters.ReciterPortraitAssets
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Neutral reciter portrait matching `develop-ref/components/ui/ReciterImage.tsx`:
 * - Immediately paints bundled local headshot (`reciter-images/`) when staged so offline mode and
 *   Roborazzi snapshots render crisp portraits with zero flash
 * - Falls back to Coil portrait photo when a valid HTTP(S) URL is present
 * - Falls back cleanly to a monochrome card tile with `CollectionProfileIconOutline`
 *   (strictly ZERO rainbow monogram gradients).
 */
@Composable
fun CollectionReciterImage(
    imageUrl: String?,
    contentDescription: String?,
    size: Dp,
    cornerRadius: Dp = 10.dp,
    iconSize: Dp = (size.value * 0.4f).dp,
    modifier: Modifier = Modifier,
    reciterLookupName: String? = null,
) {
    val context = LocalContext.current
    val colors = Bayaan.colors
    val shape = RoundedCornerShape(cornerRadius)
    val placeholderBg = if (colors.isDark) colors.text(0.08f) else colors.text(0.06f)
    val placeholderTint = colors.textSecondary(0.55f)
    val portrait = rememberLocalPortrait(reciterLookupName, contentDescription)
    val localBitmap = portrait.bitmap
    val validUrl = remember(imageUrl) {
        imageUrl?.trim()?.takeIf { url ->
            url.startsWith("https://", ignoreCase = true) || url.startsWith("http://", ignoreCase = true)
        }
    }

    Box(
        modifier = modifier
            .size(size)
            .clip(shape)
            .background(placeholderBg, shape),
        contentAlignment = Alignment.Center,
    ) {
        if (localBitmap != null) {
            Image(
                bitmap = localBitmap,
                contentDescription = contentDescription,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .fillMaxSize()
                    .testTag("collection_local_portrait"),
            )
        } else if (validUrl != null && portrait.isResolved) {
            // Not before the bundled portrait is known to be missing: it needs no network.
            SubcomposeAsyncImage(
                model = validUrl,
                contentDescription = contentDescription,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
                loading = {
                    Icon(
                        imageVector = CollectionProfileIconOutline,
                        contentDescription = null,
                        tint = placeholderTint,
                        modifier = Modifier.size(iconSize),
                    )
                },
                error = {
                    Icon(
                        imageVector = CollectionProfileIconOutline,
                        contentDescription = null,
                        tint = placeholderTint,
                        modifier = Modifier.size(iconSize),
                    )
                },
            )
        } else {
            Icon(
                imageVector = CollectionProfileIconOutline,
                contentDescription = contentDescription,
                tint = placeholderTint,
                modifier = Modifier.size(iconSize),
            )
        }
    }
}

/** A reciter's bundled portrait; [isResolved] once it is known whether there is one. */
private data class LocalPortrait(val bitmap: ImageBitmap?, val isResolved: Boolean)

/** Indexes and decodes off the main thread, except in snapshot tests ([LocalReciterSyncImageLoad]). */
@Composable
private fun rememberLocalPortrait(lookupName: String?, displayName: String?): LocalPortrait {
    val context = LocalContext.current
    if (LocalReciterSyncImageLoad.current) {
        return remember(context, lookupName, displayName) {
            LocalPortrait(ReciterPortraitAssets.loadLocalBitmap(context, lookupName, displayName), true)
        }
    }
    var portrait by remember(lookupName, displayName) {
        val cached = ReciterPortraitAssets.cachedLocalBitmap(lookupName, displayName)
        mutableStateOf(LocalPortrait(cached, cached != null))
    }
    LaunchedEffect(context, lookupName, displayName) {
        if (!portrait.isResolved) {
            withContext(Dispatchers.Main.immediate) {
                val loaded = withContext(Dispatchers.IO) {
                    ReciterPortraitAssets.loadLocalBitmap(context, lookupName, displayName)
                }
                portrait = LocalPortrait(loaded, true)
            }
        }
    }
    return portrait
}
