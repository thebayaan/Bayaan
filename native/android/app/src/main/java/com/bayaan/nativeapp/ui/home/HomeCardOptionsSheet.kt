package com.bayaan.nativeapp.ui.home

import android.content.Context
import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiHomeCardAction
import com.bayaan.core.ffi.FfiHomeCardActionId
import com.bayaan.core.ffi.FfiHomeCardOptionsInput
import com.bayaan.core.ffi.FfiHomeCardOptionsPlan
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.SheetDragHandle
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.DialogSystemBars
import com.bayaan.nativeapp.ui.theme.BayaanDimens
import kotlinx.coroutines.launch

private val DESTRUCTIVE_RED = Color(0xFFFF4444)
private val DESTRUCTIVE_BG = Color(0x1AFF4444)
private val LOVED_RED = Color(0xFFFF6B6B)

/** Exact `ProfileIcon(filled = false)` from `develop-ref/components/Icons.tsx:155-158`. */
internal val ProfileOutlineVector: ImageVector by lazy {
    ImageVector.Builder(
        name = "ProfileOutline",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2.5f,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(4f, 18f)
            curveTo(4f, 15.7908f, 5.79086f, 14f, 8f, 14f)
            horizontalLineTo(16f)
            curveTo(18.2091f, 14f, 20f, 15.7908f, 20f, 18f)
            curveTo(20f, 19.1045f, 19.1046f, 20f, 18f, 20f)
            horizontalLineTo(6f)
            curveTo(4.89543f, 20f, 4f, 19.1045f, 4f, 18f)
            close()
        }
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2.5f,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(12f, 4f)
            arcTo(3f, 3f, 0f, false, true, 12f, 10f)
            arcTo(3f, 3f, 0f, false, true, 12f, 4f)
            close()
        }
    }.build()
}

/** Exact Feather `plus-circle` icon (`HomeCardOptionsSheet.tsx:212`). */
internal val FeatherPlusCircleVector: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherPlusCircle",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(12f, 2f)
            arcTo(10f, 10f, 0f, false, true, 12f, 22f)
            arcTo(10f, 10f, 0f, false, true, 12f, 2f)
            close()
            moveTo(12f, 8f)
            verticalLineTo(16f)
            moveTo(8f, 12f)
            horizontalLineTo(16f)
        }
    }.build()
}

/** Exact Feather `minus-circle` icon (`HomeCardOptionsSheet.tsx:226`). */
internal val FeatherMinusCircleVector: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherMinusCircle",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(12f, 2f)
            arcTo(10f, 10f, 0f, false, true, 12f, 22f)
            arcTo(10f, 10f, 0f, false, true, 12f, 2f)
            close()
            moveTo(8f, 12f)
            horizontalLineTo(16f)
        }
    }.build()
}

/** Exact Feather `x-circle` icon (`AdhkarSessionOptionsSheet.tsx:51`). */
internal val FeatherXCircleVector: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherXCircle",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(12f, 2f)
            arcTo(10f, 10f, 0f, false, true, 12f, 22f)
            arcTo(10f, 10f, 0f, false, true, 12f, 2f)
            close()
            moveTo(15f, 9f)
            lineTo(9f, 15f)
            moveTo(9f, 9f)
            lineTo(15f, 15f)
        }
    }.build()
}

@Immutable
internal sealed interface HomeCardActionIconSpec {
    @Immutable
    data class Registry(
        val icon: BayaanIcon,
        val filled: Boolean = false,
        val rotationDegrees: Float = 0f,
        val sizeDp: Dp = 18.dp,
    ) : HomeCardActionIconSpec

    @Immutable
    data class Vector(
        val imageVector: ImageVector,
        val sizeDp: Dp = 18.dp,
    ) : HomeCardActionIconSpec
}

@Immutable
internal data class HomeCardActionPresentation(
    val label: String,
    val iconSpec: HomeCardActionIconSpec,
)

/** Context payload driving [HomeCardOptionsSheet] via Rust `resolveHomeCardOptions`. */
@Immutable
internal data class HomeCardOptionsRequest(
    val input: FfiHomeCardOptionsInput,
    val reciter: FfiCatalogReciter?,
    val historyEntry: FfiListeningHistoryEntry?,
    val displayReciterName: String,
    val displaySurahName: String?,
)

/** Context payload for adding a recitation from Home into a Rust `UserDb` playlist. */
@Immutable
internal data class HomeAddToPlaylistRequest(
    val surahNumber: Int,
    val reciterId: String,
    val rewayatId: String?,
    val userRecitationId: String?,
    val displayTitle: String,
)

/**
 * Loved as `SelectPlaylistSheet.tsx` shows it: an upload by its own id, a rewayah by itself, and
 * without a rewayah any saved row of the reciter's surah counts.
 */
internal fun isHomeRecitationLoved(engine: HomeFeedEngine, request: HomeAddToPlaylistRequest): Boolean =
    if (request.userRecitationId.isNullOrBlank() && request.rewayatId.isNullOrBlank()) {
        engine.listFavoriteSurahs().any {
            it.surahNumber.toInt() == request.surahNumber && it.reciterId == request.reciterId
        }
    } else {
        engine.isLovedRecitation(
            surahNumber = request.surahNumber.toUShort(),
            reciterId = request.reciterId,
            rewayatId = request.rewayatId,
            userRecitationId = request.userRecitationId,
        )
    }

/**
 * Draws the exact `AdaptiveActionSheet` hairline border strictly along the top edge, rounded top
 * corners, and left/right vertical edges — intentionally omitting the bottom edge so no stray
 * hairline stroke appears along the bottom of the screen (`HomeCardOptionsSheet.tsx:247-250`).
 */
internal fun Modifier.homeTopAndSidesSheetBorder(
    color: Color,
    cornerRadius: Dp = BayaanDimens.SheetCornerRadius,
    strokeWidth: Dp = 0.5.dp,
): Modifier = drawWithCache {
    val strokePx = strokeWidth.toPx().coerceAtLeast(1f)
    val half = strokePx / 2f
    val radius = cornerRadius.toPx().coerceAtMost(minOf(size.width / 2f, size.height))
    val path = Path().apply {
        moveTo(half, size.height)
        lineTo(half, radius)
        arcTo(
            rect = Rect(left = half, top = half, right = 2f * radius - half, bottom = 2f * radius - half),
            startAngleDegrees = 180f,
            sweepAngleDegrees = 90f,
            forceMoveTo = false,
        )
        lineTo(size.width - radius, half)
        arcTo(
            rect = Rect(
                left = size.width - 2f * radius + half,
                top = half,
                right = size.width - half,
                bottom = 2f * radius - half,
            ),
            startAngleDegrees = 270f,
            sweepAngleDegrees = 90f,
            forceMoveTo = false,
        )
        lineTo(size.width - half, size.height)
    }
    val stroke = Stroke(width = strokePx)
    onDrawWithContent {
        drawContent()
        drawPath(path = path, color = color, style = stroke)
    }
}

/**
 * Adaptive Material 3 sheet/dialog container matching `ANDROID_SPEC.md` §3.1 & `HomeCardOptionsSheet.tsx`:
 * - Phone: `ModalBottomSheet` (`20.dp` top corners, top/left/right `0.5dp` `text@0.08` hairline with
 *   zero bottom border, `SheetDragHandle`, `20.dp` horizontal padding, `40.dp` bottom padding).
 * - Tablet (`>= 600dp`): centered elevated card [Dialog] (`maxWidth = 560.dp`, `maxHeight = 760.dp`,
 *   `20.dp` all corners) — zero iOS Liquid Glass.
 */
@Composable
internal fun HomeAdaptiveSheetContainer(
    isTablet: Boolean,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = Bayaan.colors
    if (isTablet) {
        val shape = RoundedCornerShape(20.dp)
        Dialog(
            onDismissRequest = onDismiss,
            properties = DialogProperties(usePlatformDefaultWidth = false),
        ) {
            Surface(
                modifier = modifier
                    .padding(24.dp)
                    .widthIn(min = 320.dp, max = 560.dp)
                    .heightIn(max = 760.dp)
                    .border(1.dp, colors.text(0.08f), shape),
                shape = shape,
                color = colors.background,
                tonalElevation = 0.dp,
                shadowElevation = 12.dp,
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp, vertical = 20.dp),
                    content = content,
                )
            }
        }
    } else {
        val sheetShape = RoundedCornerShape(
            topStart = BayaanDimens.SheetCornerRadius,
            topEnd = BayaanDimens.SheetCornerRadius,
        )
        ModalBottomSheet(
            onDismissRequest = onDismiss,
            sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
            modifier = modifier,
            containerColor = colors.background,
            contentColor = colors.text,
            shape = sheetShape,
            scrimColor = Color.Black.copy(alpha = 0.45f),
            tonalElevation = 0.dp,
            dragHandle = null,
            contentWindowInsets = { WindowInsets(0, 0, 0, 0) },
        ) {
            DialogSystemBars(isDark = colors.isDark)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .homeTopAndSidesSheetBorder(
                        color = colors.text(0.08f),
                        cornerRadius = BayaanDimens.SheetCornerRadius,
                    )
                    .navigationBarsPadding()
                    .padding(horizontal = 20.dp)
                    .padding(bottom = 40.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                SheetDragHandle()
                content()
            }
        }
    }
}

/**
 * Resolves the localized label and exact `HomeCardOptionsSheet.tsx` icon specification for a
 * Rust-emitted [FfiHomeCardAction] using strictly verified `sheets:homeCardOptions.*` and
 * `common:actions.share` keys (`A6-V04`).
 */
internal fun resolveHomeCardActionPresentation(
    action: FfiHomeCardAction,
    isFavoriteReciter: Boolean,
    isLoved: Boolean,
    strings: BayaanStrings,
): HomeCardActionPresentation = when (action.id) {
    FfiHomeCardActionId.CONTINUE -> HomeCardActionPresentation(
        label = strings.get("sheets:homeCardOptions.continuePlaying", fallback = action.labelEn),
        iconSpec = HomeCardActionIconSpec.Registry(icon = BayaanIcon.Play, sizeDp = 18.dp),
    )
    FfiHomeCardActionId.QUEUE -> HomeCardActionPresentation(
        label = strings.get("sheets:homeCardOptions.addToQueue", fallback = action.labelEn),
        iconSpec = HomeCardActionIconSpec.Registry(
            icon = BayaanIcon.Queue,
            filled = true,
            rotationDegrees = 90f,
            sizeDp = 18.dp,
        ),
    )
    FfiHomeCardActionId.RECITER -> HomeCardActionPresentation(
        label = strings.get("sheets:homeCardOptions.goToReciter", fallback = action.labelEn),
        iconSpec = HomeCardActionIconSpec.Vector(imageVector = ProfileOutlineVector, sizeDp = 18.dp),
    )
    FfiHomeCardActionId.FAVORITE -> HomeCardActionPresentation(
        label = strings.get(
            if (isFavoriteReciter) {
                "sheets:homeCardOptions.removeReciterFromFavorites"
            } else {
                "sheets:homeCardOptions.addReciterToFavorites"
            },
            fallback = action.labelEn,
        ),
        iconSpec = HomeCardActionIconSpec.Registry(
            icon = BayaanIcon.Star,
            filled = isFavoriteReciter,
            sizeDp = 18.dp,
        ),
    )
    FfiHomeCardActionId.LOVE -> HomeCardActionPresentation(
        label = strings.get(
            if (isLoved) {
                "sheets:homeCardOptions.removeFromLoved"
            } else {
                "sheets:homeCardOptions.addToLoved"
            },
            fallback = action.labelEn,
        ),
        iconSpec = HomeCardActionIconSpec.Registry(
            icon = BayaanIcon.Heart,
            filled = isLoved,
            sizeDp = 22.dp,
        ),
    )
    FfiHomeCardActionId.COLLECTION -> HomeCardActionPresentation(
        label = strings.get("sheets:homeCardOptions.addToCollection", fallback = action.labelEn),
        iconSpec = HomeCardActionIconSpec.Vector(imageVector = FeatherPlusCircleVector, sizeDp = 18.dp),
    )
    FfiHomeCardActionId.SHARE -> HomeCardActionPresentation(
        label = strings.get("common:actions.share", fallback = action.labelEn),
        iconSpec = HomeCardActionIconSpec.Registry(icon = BayaanIcon.Share, sizeDp = 18.dp),
    )
    FfiHomeCardActionId.REMOVE -> HomeCardActionPresentation(
        label = strings.get("sheets:homeCardOptions.removeFromRecents", fallback = action.labelEn),
        iconSpec = HomeCardActionIconSpec.Vector(imageVector = FeatherMinusCircleVector, sizeDp = 18.dp),
    )
}

@Composable
private fun HomeCardActionIcon(
    spec: HomeCardActionIconSpec,
    tint: Color,
) {
    Box(
        modifier = Modifier.size(22.dp),
        contentAlignment = Alignment.Center,
    ) {
        when (spec) {
            is HomeCardActionIconSpec.Registry -> {
                BayaanIconImage(
                    icon = spec.icon,
                    contentDescription = null,
                    tint = tint,
                    filled = spec.filled,
                    modifier = Modifier
                        .size(spec.sizeDp)
                        .then(
                            if (spec.rotationDegrees != 0f) {
                                Modifier.rotate(spec.rotationDegrees)
                            } else {
                                Modifier
                            },
                        ),
                )
            }
            is HomeCardActionIconSpec.Vector -> {
                Icon(
                    imageVector = spec.imageVector,
                    contentDescription = null,
                    tint = tint,
                    modifier = Modifier.size(spec.sizeDp),
                )
            }
        }
    }
}

/**
 * Production `HomeCardOptionsSheet` (`develop-ref/components/sheets/HomeCardOptionsSheet.tsx`):
 * renders the exact Rust-resolved [FfiHomeCardOptionsPlan] with centered header (`18sp Bold` +
 * `13sp Medium` tertiary subtitle), grouped action card (`text @ 0.04` fill, `1dp text @ 0.06`
 * border, `12dp` radius, `14dp` inset dividers, monochrome `100%` `colors.text` icons), and a
 * separate red destructive card for `Remove from recents`.
 */
@Composable
internal fun HomeCardOptionsSheet(
    plan: FfiHomeCardOptionsPlan,
    request: HomeCardOptionsRequest,
    isTablet: Boolean,
    onAction: (FfiHomeCardActionId) -> Unit,
    onDismiss: () -> Unit,
) {
    HomeAdaptiveSheetContainer(
        isTablet = isTablet,
        onDismiss = onDismiss,
    ) {
        HomeCardOptionsSheetContent(
            plan = plan,
            request = request,
            onAction = { actionId ->
                onDismiss()
                onAction(actionId)
            },
        )
    }
}

/** Pure inner content of [HomeCardOptionsSheet], also directly snapshot-testable in Roborazzi. */
@Composable
internal fun HomeCardOptionsSheetContent(
    plan: FfiHomeCardOptionsPlan,
    request: HomeCardOptionsRequest,
    onAction: (FfiHomeCardActionId) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val primaryActions = remember(plan.actions) { plan.actions.filter { !it.destructive } }
    val destructiveActions = remember(plan.actions) { plan.actions.filter { it.destructive } }
    val cardShape = RoundedCornerShape(12.dp)

    val displayTitle = request.displaySurahName?.takeIf { it.isNotBlank() } ?: plan.title
    val displaySubtitle = if (request.displaySurahName != null) {
        request.displayReciterName
    } else {
        plan.subtitle
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .testTag("home_card_options_sheet"),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            text = displayTitle,
            style = Bayaan.type.style(18f, FontWeight.Bold),
            color = colors.text,
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.fillMaxWidth(),
        )
        if (!displaySubtitle.isNullOrBlank()) {
            Spacer(modifier = Modifier.height(2.dp))
            Text(
                text = displaySubtitle,
                style = Bayaan.type.style(13f, FontWeight.Medium),
                color = colors.textTertiary,
                textAlign = TextAlign.Center,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.fillMaxWidth(),
            )
        }

        Spacer(modifier = Modifier.height(14.dp))

        if (primaryActions.isNotEmpty()) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(cardShape)
                    .background(colors.text(0.04f), cardShape)
                    .border(1.dp, colors.text(0.06f), cardShape),
            ) {
                primaryActions.forEachIndexed { index, action ->
                    val presentation = resolveHomeCardActionPresentation(
                        action = action,
                        isFavoriteReciter = request.input.isFavoriteReciter,
                        isLoved = request.input.isLoved,
                        strings = strings,
                    )
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable(role = Role.Button) { onAction(action.id) }
                            .padding(horizontal = 14.dp, vertical = 11.dp)
                            .testTag("home_card_action_${action.id.name.lowercase()}"),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        HomeCardActionIcon(
                            spec = presentation.iconSpec,
                            tint = colors.text,
                        )
                        Text(
                            text = presentation.label,
                            style = Bayaan.type.style(14f, FontWeight.SemiBold),
                            color = colors.text,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                    }
                    if (index < primaryActions.lastIndex) {
                        HorizontalDivider(
                            thickness = 1.dp,
                            color = colors.text(0.06f),
                            modifier = Modifier.padding(horizontal = 14.dp),
                        )
                    }
                }
            }
        }

        if (destructiveActions.isNotEmpty()) {
            Spacer(modifier = Modifier.height(8.dp))
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(bottom = 8.dp)
                    .clip(cardShape)
                    .background(DESTRUCTIVE_BG, cardShape),
            ) {
                destructiveActions.forEachIndexed { index, action ->
                    val presentation = resolveHomeCardActionPresentation(
                        action = action,
                        isFavoriteReciter = request.input.isFavoriteReciter,
                        isLoved = request.input.isLoved,
                        strings = strings,
                    )
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable(role = Role.Button) { onAction(action.id) }
                            .padding(horizontal = 14.dp, vertical = 11.dp)
                            .testTag("home_card_action_${action.id.name.lowercase()}"),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        HomeCardActionIcon(
                            spec = presentation.iconSpec,
                            tint = DESTRUCTIVE_RED,
                        )
                        Text(
                            text = presentation.label,
                            style = Bayaan.type.style(14f, FontWeight.SemiBold),
                            color = DESTRUCTIVE_RED,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                    }
                    if (index < destructiveActions.lastIndex) {
                        HorizontalDivider(
                            thickness = 1.dp,
                            color = DESTRUCTIVE_RED.copy(alpha = 0.16f),
                            modifier = Modifier.padding(horizontal = 14.dp),
                        )
                    }
                }
            }
        }
    }
}

/**
 * `AdhkarSessionOptionsSheet` (`develop-ref/components/sheets/AdhkarSessionOptionsSheet.tsx`):
 * single destructive action card stopping the active Adhkar playback session with `x-circle`.
 */
@Composable
internal fun AdhkarSessionOptionsSheet(
    displayTitle: String,
    positionSubtitle: String,
    isTablet: Boolean,
    onStopSession: () -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val stopLabel = strings.get("home:adhkar.stopSession", fallback = "Stop adhkar")
    val cardShape = RoundedCornerShape(12.dp)

    HomeAdaptiveSheetContainer(
        isTablet = isTablet,
        onDismiss = onDismiss,
    ) {
        Text(
            text = displayTitle,
            style = Bayaan.type.style(18f, FontWeight.Bold),
            color = colors.text,
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.fillMaxWidth(),
        )
        if (positionSubtitle.isNotBlank()) {
            Spacer(modifier = Modifier.height(4.dp))
            Text(
                text = positionSubtitle,
                style = Bayaan.type.style(13f, FontWeight.Medium),
                color = colors.textTertiary,
                textAlign = TextAlign.Center,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.fillMaxWidth(),
            )
        }
        Spacer(modifier = Modifier.height(16.dp))
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clip(cardShape)
                .background(DESTRUCTIVE_BG, cardShape)
                .clickable(role = Role.Button) {
                    onDismiss()
                    onStopSession()
                }
                .padding(horizontal = 14.dp, vertical = 11.dp)
                .testTag("home_adhkar_stop_session"),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Icon(
                imageVector = FeatherXCircleVector,
                contentDescription = null,
                tint = DESTRUCTIVE_RED,
                modifier = Modifier.size(18.dp),
            )
            Text(
                text = stopLabel,
                style = Bayaan.type.style(14f, FontWeight.SemiBold),
                color = DESTRUCTIVE_RED,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
        }
    }
}

/** Longest playlist name Rust `validatePlaylistName` accepts (`CreatePlaylistSheet.tsx` `maxLength`). */
private const val PLAYLIST_NAME_MAX_LENGTH = 50

/** Cuts [name] to the longest name allowed, counted in code points as Rust does, so no emoji is split. */
internal fun capPlaylistName(name: String): String =
    if (name.codePointCount(0, name.length) > PLAYLIST_NAME_MAX_LENGTH) {
        name.substring(0, name.offsetByCodePoints(0, PLAYLIST_NAME_MAX_LENGTH))
    } else {
        name
    }

/**
 * Add-to-Playlist modal sheet backed strictly by Rust `UserDb` playlists (`listPlaylists`,
 * `validatePlaylistName`, `pickNextPlaylistColor`, `createPlaylist`, `addPlaylistTrackDedup`).
 *
 * [onSelectPlaylist] adds the surah to a playlist, [onCreatePlaylist] creates one and adds it there.
 * Both return null on success, which closes the sheet, or the error text to show.
 *
 * With a reciter the sheet also offers Loved; [onToggleLoved] leaves the sheet open.
 */
@Composable
internal fun HomeAddToPlaylistSheet(
    request: HomeAddToPlaylistRequest,
    playlists: List<FfiUserPlaylist>,
    isTablet: Boolean,
    onSelectPlaylist: suspend (FfiUserPlaylist) -> String?,
    onCreatePlaylist: suspend (String) -> String?,
    onDismiss: () -> Unit,
    isLoved: Boolean = false,
    onToggleLoved: () -> Unit = {},
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val scope = rememberCoroutineScope()
    var newName by remember { mutableStateOf("") }
    var errorText by remember { mutableStateOf<String?>(null) }
    var isBusy by remember { mutableStateOf(false) }

    fun submit(action: suspend () -> String?) {
        if (isBusy) return
        isBusy = true
        errorText = null
        scope.launch {
            try {
                val error = action()
                if (error == null) onDismiss() else errorText = error
            } finally {
                isBusy = false
            }
        }
    }

    HomeAdaptiveSheetContainer(
        isTablet = isTablet,
        onDismiss = onDismiss,
    ) {
        Text(
            text = strings.get("sheets:homeCardOptions.addToCollection", fallback = "Add to collection"),
            style = Bayaan.type.style(18f, FontWeight.Bold),
            color = colors.text,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(modifier = Modifier.height(4.dp))
        Text(
            text = request.displayTitle,
            style = Bayaan.type.style(13f, FontWeight.Medium),
            color = colors.textTertiary,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.fillMaxWidth(),
        )

        Spacer(modifier = Modifier.height(14.dp))

        // Loved, create and the playlists scroll together, as in RN, so a short screen can reach them all.
        val scrollState = rememberScrollState()
        // The error sits under the create field, which may be scrolled away.
        LaunchedEffect(errorText) { if (errorText != null) scrollState.animateScrollTo(0) }
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(scrollState),
        ) {
            if (request.reciterId.isNotBlank()) {
                HomeLovedRow(loved = isLoved, onToggle = onToggleLoved)
                Spacer(modifier = Modifier.height(14.dp))
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                OutlinedTextField(
                    value = newName,
                    onValueChange = {
                        newName = capPlaylistName(it)
                        errorText = null
                    },
                    placeholder = {
                        Text(
                            text = strings.get(
                                "sheets:createPlaylist.namePlaceholder",
                                fallback = "e.g., Morning Recitations",
                            ),
                            style = Bayaan.type.style(14f, FontWeight.Normal),
                            color = colors.textSecondary(0.6f),
                        )
                    },
                    singleLine = true,
                    textStyle = Bayaan.type.style(14f, FontWeight.Medium).copy(color = colors.text),
                    colors = OutlinedTextFieldDefaults.colors(
                        focusedBorderColor = colors.readablePrimary,
                        unfocusedBorderColor = colors.text(0.14f),
                        focusedTextColor = colors.text,
                        unfocusedTextColor = colors.text,
                    ),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier
                        .weight(1f)
                        .testTag("home_create_playlist_input"),
                )
                TextButton(
                    onClick = {
                        val pendingName = newName
                        submit { onCreatePlaylist(pendingName) }
                    },
                    enabled = newName.isNotBlank() && !isBusy,
                    modifier = Modifier.testTag("home_create_playlist_button"),
                ) {
                    Text(
                        text = strings.get("common:actions.create", fallback = "Create"),
                        style = Bayaan.type.style(14f, FontWeight.SemiBold),
                        color = if (newName.isNotBlank() && !isBusy) colors.readablePrimary else colors.text(0.35f),
                    )
                }
            }

            if (!errorText.isNullOrBlank()) {
                Spacer(modifier = Modifier.height(4.dp))
                Text(
                    text = errorText!!,
                    style = Bayaan.type.style(12f, FontWeight.Medium),
                    color = DESTRUCTIVE_RED,
                    modifier = Modifier.fillMaxWidth(),
                )
            }

            Spacer(modifier = Modifier.height(14.dp))

            Text(
                text = strings.get("sheets:selectPlaylist.yourPlaylists", fallback = "Your Playlists"),
                style = Bayaan.type.style(13f, FontWeight.SemiBold),
                color = colors.textSecondary(0.75f),
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(bottom = 8.dp),
            )

            if (playlists.isEmpty()) {
                Text(
                    text = strings.get(
                        "sheets:selectPlaylist.empty",
                        fallback = "No playlists yet. Create your first playlist above!",
                    ),
                    style = Bayaan.type.style(13f, FontWeight.Normal),
                    color = colors.textSecondary(0.70f),
                    textAlign = TextAlign.Center,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 16.dp),
                )
            } else {
                val cardShape = RoundedCornerShape(12.dp)
                LazyColumn(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 260.dp)
                        .clip(cardShape)
                        .background(colors.text(0.04f), cardShape)
                        .border(1.dp, colors.text(0.06f), cardShape)
                        .testTag("home_playlist_list"),
                ) {
                    itemsIndexed(playlists, key = { _, it -> it.id }) { index, playlist ->
                        val accent = parseHexColor(playlist.color, fallback = colors.primary)
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable(enabled = !isBusy, role = Role.Button) {
                                    submit { onSelectPlaylist(playlist) }
                                }
                                .testTag("home_playlist_option_${playlist.id}")
                                .padding(horizontal = 14.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(32.dp)
                                    .clip(CircleShape)
                                    .background(accent.copy(alpha = 0.18f)),
                                contentAlignment = Alignment.Center,
                            ) {
                                BayaanIconImage(
                                    icon = BayaanIcon.Playlist,
                                    contentDescription = null,
                                    tint = accent,
                                    modifier = Modifier.size(16.dp),
                                )
                            }
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = playlist.name,
                                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                                    color = colors.text,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                Text(
                                    text = strings.surahCount(playlist.itemCount.toInt()),
                                    style = Bayaan.type.style(11.5f, FontWeight.Normal),
                                    color = colors.textSecondary(0.72f),
                                    maxLines = 1,
                                )
                            }
                        }
                        if (index < playlists.lastIndex) {
                            HorizontalDivider(
                                thickness = 1.dp,
                                color = colors.text(0.06f),
                                modifier = Modifier.padding(horizontal = 14.dp),
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun HomeLovedRow(loved: Boolean, onToggle: () -> Unit) {
    val colors = Bayaan.colors
    val shape = RoundedCornerShape(12.dp)
    val tint = if (loved) LOVED_RED else colors.text
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(if (loved) LOVED_RED.copy(alpha = 0.08f) else colors.text(0.04f))
            .border(1.dp, if (loved) LOVED_RED.copy(alpha = 0.20f) else colors.text(0.06f), shape)
            .toggleable(value = loved, role = Role.Checkbox, onValueChange = { onToggle() })
            .testTag("home_playlist_loved")
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        BayaanIconImage(
            icon = BayaanIcon.Heart,
            contentDescription = null,
            tint = tint,
            filled = loved,
            modifier = Modifier.size(24.dp),
        )
        Text(
            text = LocalBayaanStrings.current.get("sheets:selectPlaylist.loved", fallback = "Loved"),
            style = Bayaan.type.style(14f, FontWeight.SemiBold),
            color = tint,
            modifier = Modifier.weight(1f),
        )
    }
}

/**
 * Shares a reciter or recitation using Android's `Intent.ACTION_SEND` (`text/plain`) embedding
 * the localized message and canonical Rust `bayaan.app` URL (`ANDROID_SPEC.md` §3.2).
 */
internal fun shareHomeItemViaAndroidIntent(
    context: Context,
    message: String,
    url: String,
) {
    val body = if (url.isNotBlank()) "$message\n$url" else message
    val sendIntent = Intent(Intent.ACTION_SEND).apply {
        type = "text/plain"
        putExtra(Intent.EXTRA_TEXT, body)
    }
    val chooser = Intent.createChooser(sendIntent, null).apply {
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    runCatching { context.startActivity(chooser) }
}
