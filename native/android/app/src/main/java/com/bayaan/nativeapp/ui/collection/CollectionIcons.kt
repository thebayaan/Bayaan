package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage

/** Exact `Icons.tsx:147-161` ProfileIcon (filled) for Reciters category & hero headers. */
val CollectionProfileIconFilled: ImageVector by lazy {
    ImageVector.Builder(
        name = "CollectionProfileIconFilled",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(fill = SolidColor(Color.Black)) {
            moveTo(4f, 18f)
            curveTo(4f, 15.7908f, 5.79086f, 14f, 8f, 14f)
            horizontalLineTo(16f)
            curveTo(18.2091f, 14f, 20f, 15.7908f, 20f, 18f)
            verticalLineTo(18f)
            curveTo(20f, 19.1045f, 19.1046f, 20f, 18f, 20f)
            horizontalLineTo(6f)
            curveTo(4.89543f, 20f, 4f, 19.1045f, 4f, 18f)
            close()
        }
        path(fill = SolidColor(Color.Black)) {
            moveTo(15f, 7f)
            arcTo(3f, 3f, 0f, isMoreThanHalf = true, isPositiveArc = true, 9f, 7f)
            arcTo(3f, 3f, 0f, isMoreThanHalf = true, isPositiveArc = true, 15f, 7f)
            close()
        }
    }.build()
}

/** Exact `Icons.tsx:147-161` ProfileIcon (outline) for `ReciterImage` neutral placeholders. */
val CollectionProfileIconOutline: ImageVector by lazy {
    ImageVector.Builder(
        name = "CollectionProfileIconOutline",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 1.6f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(4f, 18f)
            curveTo(4f, 15.7908f, 5.79086f, 14f, 8f, 14f)
            horizontalLineTo(16f)
            curveTo(18.2091f, 14f, 20f, 15.7908f, 20f, 18f)
            verticalLineTo(18f)
            curveTo(20f, 19.1045f, 19.1046f, 20f, 18f, 20f)
            horizontalLineTo(6f)
            curveTo(4.89543f, 20f, 4f, 19.1045f, 4f, 18f)
            close()
        }
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 1.6f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(15f, 7f)
            arcTo(3f, 3f, 0f, isMoreThanHalf = true, isPositiveArc = true, 9f, 7f)
            arcTo(3f, 3f, 0f, isMoreThanHalf = true, isPositiveArc = true, 15f, 7f)
            close()
        }
    }.build()
}

/** Renders the canonical icon for each of the 7 `origin/develop` Collection categories. */
@Composable
fun CollectionCategoryIcon(
    category: CollectionCategoryId,
    tint: Color = category.tintColor,
    size: Dp = 22.dp,
) {
    when (category) {
        CollectionCategoryId.PLAYLISTS -> BayaanIconImage(
            icon = BayaanIcon.Playlist,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(size),
        )
        CollectionCategoryId.RECITERS -> Icon(
            imageVector = CollectionProfileIconFilled,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(size),
        )
        CollectionCategoryId.DOWNLOADS -> BayaanIconImage(
            icon = BayaanIcon.Download,
            contentDescription = null,
            tint = tint,
            filled = true,
            modifier = Modifier.size(size),
        )
        CollectionCategoryId.LOVED -> BayaanIconImage(
            icon = BayaanIcon.Heart,
            contentDescription = null,
            tint = tint,
            filled = true,
            modifier = Modifier.size(size),
        )
        CollectionCategoryId.BOOKMARKS -> Icon(
            imageVector = BayaanMushafIcons.BookmarkOutline,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(size),
        )
        CollectionCategoryId.NOTES -> Icon(
            imageVector = BayaanMushafIcons.FileText,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(size),
        )
        CollectionCategoryId.UPLOADS -> BayaanIconImage(
            icon = BayaanIcon.Microphone,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(size),
        )
    }
}
