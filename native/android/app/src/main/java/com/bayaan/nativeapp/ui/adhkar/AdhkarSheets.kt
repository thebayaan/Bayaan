package com.bayaan.nativeapp.ui.adhkar

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.BorderStroke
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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiDhikrEntry
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.MenuAnchorPoint
import com.bayaan.nativeapp.ui.components.SheetDragHandle
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.components.TabletSheetPresentation
import com.bayaan.nativeapp.ui.components.skipLayoutWithoutRoom
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.DialogSystemBars
import com.bayaan.nativeapp.ui.theme.BayaanDimens
import com.bayaan.nativeapp.ui.theme.windowDp
import java.io.File

private const val SAMPLE_ARABIC = "بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ"
private const val SAMPLE_TRANSLATION =
    "In the name of Allah, the Most Gracious, the Most Merciful"
private const val SAMPLE_TRANSLITERATION = "Bismillahir Rahmanir Raheem"

/**
 * Exact Feather `copy` stroke icon (`24x24`, `strokeWidth = 2`, 100% alpha on both shapes)
 * matching `AdhkarCopyOptionsSheet.tsx:160` and `AdhkarAudioControls.tsx`.
 */
internal val FeatherCopyVector: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherCopy",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        // Front rounded rectangle: x=9 y=9 w=13 h=13 rx=2 ry=2
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(11f, 9f)
            horizontalLineTo(20f)
            arcTo(2f, 2f, 0f, false, true, 22f, 11f)
            verticalLineTo(20f)
            arcTo(2f, 2f, 0f, false, true, 20f, 22f)
            horizontalLineTo(11f)
            arcTo(2f, 2f, 0f, false, true, 9f, 20f)
            verticalLineTo(11f)
            arcTo(2f, 2f, 0f, false, true, 11f, 9f)
            close()
        }
        // Rear bracket: M5 15 H4 a2 2 0 0 1-2-2 V4 a2 2 0 0 1 2-2 h9 a2 2 0 0 1 2 2 v1
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(5f, 15f)
            horizontalLineTo(4f)
            arcTo(2f, 2f, 0f, false, true, 2f, 13f)
            verticalLineTo(4f)
            arcTo(2f, 2f, 0f, false, true, 4f, 2f)
            horizontalLineTo(13f)
            arcTo(2f, 2f, 0f, false, true, 15f, 4f)
            verticalLineTo(5f)
        }
    }.build()
}

/**
 * Draws the exact `AdaptiveActionSheet` hairline border strictly along the top edge, top-corner
 * arcs, and left/right edges — intentionally omitting the bottom edge (`AdhkarLayoutSheet.tsx:253-256`,
 * `AdhkarCopyOptionsSheet.tsx:189-192`).
 */
internal fun Modifier.adhkarTopAndSidesSheetBorder(
    color: Color,
    cornerRadius: Dp = BayaanDimens.SheetCornerRadius,
    strokeWidth: Dp = 0.5.dp,
): Modifier = drawWithContent {
    drawContent()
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
    drawPath(path = path, color = color, style = Stroke(width = strokePx))
}

/** Exact `AdhkarLayoutSheet.tsx:252` phone detent fraction (`SCREEN_HEIGHT * 0.6`). */
internal const val ADHKAR_LAYOUT_SHEET_HEIGHT_FRACTION = 0.60f

// ── Adaptive Sheet Container (Phone ModalBottomSheet / Tablet card or menu) ───

@Composable
private fun AdaptiveAdhkarSheet(
    onDismiss: () -> Unit,
    isMenuWidth: Boolean = false,
    phoneHeightFraction: Float? = null,
    phoneHorizontalPadding: Dp = 16.dp,
    phoneBottomPadding: Dp = 40.dp,
    paneLabel: String? = null,
    menuAnchor: MenuAnchorPoint? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val config = LocalConfiguration.current
    val isTablet = TabletLayout.usesSidebar(config.screenWidthDp, config.screenHeightDp)
    val colors = Bayaan.colors

    if (isTablet) {
        AdaptiveActionSheet(
            onDismiss = onDismiss,
            tabletPresentation = if (isMenuWidth) TabletSheetPresentation.MENU else TabletSheetPresentation.CARD,
            paneLabel = paneLabel,
            isTabletOverride = true,
            menuAnchor = menuAnchor,
            content = content,
        )
    } else {
        val sheetShape = RoundedCornerShape(
            topStart = BayaanDimens.SheetCornerRadius,
            topEnd = BayaanDimens.SheetCornerRadius,
        )
        val phoneHeightModifier = if (phoneHeightFraction != null) {
            Modifier.height(windowDp(config.screenHeightDp * phoneHeightFraction))
        } else {
            Modifier
        }
        ModalBottomSheet(
            onDismissRequest = onDismiss,
            modifier = Modifier.skipLayoutWithoutRoom(),
            sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
            containerColor = colors.background,
            contentColor = colors.text,
            shape = sheetShape,
            scrimColor = Color.Black.copy(alpha = AdaptiveSheetMetrics.CardScrimAlpha),
            tonalElevation = 0.dp,
            dragHandle = null,
            contentWindowInsets = { WindowInsets(0, 0, 0, 0) },
        ) {
            DialogSystemBars(isDark = colors.isDark)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .then(phoneHeightModifier)
                    .adhkarTopAndSidesSheetBorder(
                        color = colors.text(0.08f),
                        cornerRadius = BayaanDimens.SheetCornerRadius,
                    )
                    .navigationBarsPadding()
                    .padding(horizontal = phoneHorizontalPadding)
                    .padding(bottom = phoneBottomPadding),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                SheetDragHandle()
                content()
            }
        }
    }
}

// ── 1. Adhkar Layout Sheet (`AdhkarLayoutSheet.tsx`) ──────────────────────────

@Composable
fun AdhkarLayoutSheet(
    settings: AdhkarLayoutSettings,
    assetsRootDir: File?,
    onSettingsChange: ((AdhkarLayoutSettings) -> AdhkarLayoutSettings) -> Unit,
    onDismiss: () -> Unit,
) {
    val config = LocalConfiguration.current
    val isTablet = TabletLayout.usesSidebar(config.screenWidthDp, config.screenHeightDp)
    AdaptiveAdhkarSheet(
        onDismiss = onDismiss,
        phoneHeightFraction = ADHKAR_LAYOUT_SHEET_HEIGHT_FRACTION,
        phoneHorizontalPadding = 16.dp,
        phoneBottomPadding = 0.dp,
        paneLabel = bayaanString("sheets:adhkarLayout.title"),
    ) {
        AdhkarLayoutSheetContent(
            settings = settings,
            assetsRootDir = assetsRootDir,
            onSettingsChange = onSettingsChange,
            modifier = if (isTablet) Modifier.fillMaxWidth() else Modifier.weight(1f).fillMaxWidth(),
        )
    }
}

@Composable
fun AdhkarLayoutSheetContent(
    settings: AdhkarLayoutSettings,
    assetsRootDir: File?,
    onSettingsChange: ((AdhkarLayoutSettings) -> AdhkarLayoutSettings) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val context = LocalContext.current
    val strings = LocalBayaanStrings.current
    val arabicFont = remember(context, assetsRootDir) {
        AdhkarAssets.uthmaniFontFamily(context, assetsRootDir)
    }

    val title = bayaanString("sheets:adhkarLayout.title")
    val arabicHeader = bayaanString("sheets:adhkarLayout.arabicText")
    val translationHeader = bayaanString("common:terms.translation")
    val transliterationHeader = bayaanString("sheets:copy.transliteration")
    val fontSizeLabel = bayaanString("sheets:adhkarLayout.fontSize")
    val showTranslationLabel = bayaanString("sheets:adhkarLayout.showTranslation")
    val showTransliterationLabel = bayaanString("sheets:adhkarLayout.showTransliteration")

    Column(
        modifier = modifier
            .fillMaxWidth()
            .verticalScroll(rememberScrollState())
            .testTag("adhkar_layout_sheet"),
    ) {
        Text(
            text = title,
            style = Bayaan.type.style(size = 20f, weight = FontWeight.Bold),
            color = colors.text,
            textAlign = TextAlign.Center,
            modifier = Modifier
                .fillMaxWidth()
                .padding(bottom = 16.dp),
        )

        // Arabic Text Section
        SheetSectionLabel(arabicHeader)
        SheetCard {
            FontSizeStepperControl(
                sectionLabel = arabicHeader,
                label = fontSizeLabel,
                step = settings.arabicFontStep,
                onStepChange = { next ->
                    onSettingsChange { it.copy(arabicFontStep = next) }
                },
                sampleText = SAMPLE_ARABIC,
                sampleFontSizeSp = settings.arabicFontSizeSp,
                sampleFontFamily = arabicFont,
                isArabic = true,
                testTagPrefix = "arabic_font",
            )
        }

        Spacer(modifier = Modifier.height(16.dp))

        // Translation Section
        SheetSectionLabel(translationHeader)
        SheetCard {
            SheetToggleRow(
                label = showTranslationLabel,
                checked = settings.showTranslation,
                onCheckedChange = { checked ->
                    onSettingsChange { it.withShowTranslation(strings.language, checked) }
                },
                testTag = "toggle_show_translation",
            )
            if (settings.showTranslation) {
                HorizontalDivider(
                    thickness = Dp.Hairline,
                    color = colors.text(0.06f),
                    modifier = Modifier.padding(vertical = 8.dp),
                )
                FontSizeStepperControl(
                    sectionLabel = translationHeader,
                    label = fontSizeLabel,
                    step = settings.translationFontStep,
                    onStepChange = { next ->
                        onSettingsChange { it.copy(translationFontStep = next) }
                    },
                    sampleText = SAMPLE_TRANSLATION,
                    sampleFontSizeSp = settings.translationFontSizeSp,
                    sampleFontFamily = Bayaan.type.family,
                    isArabic = false,
                    testTagPrefix = "translation_font",
                )
            }
        }

        Spacer(modifier = Modifier.height(16.dp))

        // Transliteration Section
        SheetSectionLabel(transliterationHeader)
        SheetCard {
            SheetToggleRow(
                label = showTransliterationLabel,
                checked = settings.showTransliteration,
                onCheckedChange = { checked ->
                    onSettingsChange { it.withShowTransliteration(strings.language, checked) }
                },
                testTag = "toggle_show_transliteration",
            )
            if (settings.showTransliteration) {
                HorizontalDivider(
                    thickness = Dp.Hairline,
                    color = colors.text(0.06f),
                    modifier = Modifier.padding(vertical = 8.dp),
                )
                FontSizeStepperControl(
                    sectionLabel = transliterationHeader,
                    label = fontSizeLabel,
                    step = settings.transliterationFontStep,
                    onStepChange = { next ->
                        onSettingsChange { it.copy(transliterationFontStep = next) }
                    },
                    sampleText = SAMPLE_TRANSLITERATION,
                    sampleFontSizeSp = settings.transliterationFontSizeSp,
                    sampleFontFamily = Bayaan.type.family,
                    isArabic = false,
                    testTagPrefix = "transliteration_font",
                )
            }
        }

        Spacer(modifier = Modifier.height(40.dp))
    }
}

@Composable
private fun SheetSectionLabel(text: String) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    Text(
        text = if (strings.isRtl) text else text.uppercase(),
        style = Bayaan.type.style(
            size = 10.5f,
            weight = FontWeight.SemiBold,
            letterSpacing = if (strings.isRtl) 0.sp else 1.2.sp,
        ),
        color = colors.textTertiary,
        modifier = Modifier.padding(start = 4.dp, bottom = 8.dp),
    )
}

@Composable
private fun SheetCard(content: @Composable ColumnScope.() -> Unit) {
    val colors = Bayaan.colors
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(14.dp),
        color = colors.text(0.04f),
        border = BorderStroke(1.dp, colors.text(0.06f)),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 5.dp),
            content = content,
        )
    }
}

@Composable
private fun SheetToggleRow(
    label: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    testTag: String,
) {
    val colors = Bayaan.colors
    // One control for TalkBack: the row carries the name and the state.
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .testTag(testTag)
            .toggleable(value = checked, role = Role.Switch, onValueChange = onCheckedChange)
            // The switch measures 32dp without its own click, so this keeps the row 56dp high.
            .padding(vertical = 12.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = label,
            style = Bayaan.type.style(size = 13.5f, weight = FontWeight.Medium),
            color = colors.text(0.85f),
            modifier = Modifier
                .weight(1f)
                .padding(end = 10.dp),
        )
        // NativeSwitch.android.tsx monochrome track/thumb palette at 0.8x scale
        Switch(
            checked = checked,
            onCheckedChange = null,
            modifier = Modifier.scale(0.8f),
            colors = SwitchDefaults.colors(
                checkedThumbColor = Color.White,
                checkedTrackColor = colors.text(0.65f),
                checkedBorderColor = Color.Transparent,
                uncheckedThumbColor = colors.text(0.45f),
                uncheckedTrackColor = colors.text(0.10f),
                uncheckedBorderColor = colors.text(0.45f),
            ),
        )
    }
}

@Composable
private fun FontSizeStepperControl(
    sectionLabel: String,
    label: String,
    step: Int,
    onStepChange: (Int) -> Unit,
    sampleText: String,
    sampleFontSizeSp: Float,
    sampleFontFamily: FontFamily,
    isArabic: Boolean,
    testTagPrefix: String,
) {
    val colors = Bayaan.colors
    val canDecrease = step > AdhkarLayoutSettings.MIN_STEP
    val canIncrease = step < AdhkarLayoutSettings.MAX_STEP
    // Each button is named by its section and the size it sets.
    val minusName = "$sectionLabel, $label, " +
        bayaanNumber((step - 1).coerceAtLeast(AdhkarLayoutSettings.MIN_STEP))
    val plusName = "$sectionLabel, $label, " +
        bayaanNumber((step + 1).coerceAtMost(AdhkarLayoutSettings.MAX_STEP))

    Column(modifier = Modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = 8.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = label,
                style = Bayaan.type.style(size = 13.5f, weight = FontWeight.Medium),
                color = colors.text(0.85f),
            )
            Row(
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .testTag("${testTagPrefix}_minus")
                        .clickable(enabled = canDecrease, role = Role.Button) {
                            onStepChange((step - 1).coerceAtLeast(AdhkarLayoutSettings.MIN_STEP))
                        }
                        .semantics { contentDescription = minusName }
                        .padding(6.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Remove,
                        contentDescription = null,
                        tint = if (canDecrease) colors.text else colors.textSecondary,
                        modifier = Modifier.size(18.dp),
                    )
                }

                Text(
                    text = bayaanNumber(step),
                    style = Bayaan.type.style(size = 13f, weight = FontWeight.Medium),
                    color = colors.text,
                    modifier = Modifier
                        .padding(horizontal = 10.dp)
                        .testTag("${testTagPrefix}_value")
                        .semantics { liveRegion = LiveRegionMode.Polite },
                )

                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .testTag("${testTagPrefix}_plus")
                        .clickable(enabled = canIncrease, role = Role.Button) {
                            onStepChange((step + 1).coerceAtMost(AdhkarLayoutSettings.MAX_STEP))
                        }
                        .semantics { contentDescription = plusName }
                        .padding(6.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Add,
                        contentDescription = null,
                        tint = if (canIncrease) colors.text else colors.textSecondary,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }
        }

        // Borderless transparent live preview matching `AdhkarLayoutSheet.tsx:334-349`
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 5.dp)
                .padding(horizontal = 8.dp, vertical = 10.dp)
                .alpha(0.80f),
        ) {
            if (isArabic) {
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    Text(
                        text = sampleText,
                        style = TextStyle(
                            fontFamily = sampleFontFamily,
                            fontSize = sampleFontSizeSp.sp,
                            lineHeight = (sampleFontSizeSp * 1.65f).sp,
                            color = colors.text,
                            textAlign = TextAlign.Right,
                            textDirection = TextDirection.Rtl,
                        ),
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            } else {
                Text(
                    text = sampleText,
                    style = TextStyle(
                        fontFamily = sampleFontFamily,
                        fontSize = sampleFontSizeSp.sp,
                        lineHeight = (sampleFontSizeSp * 1.45f).sp,
                        color = colors.text,
                    ),
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        }
    }
}

// ── 2. Adhkar Copy Options Sheet (`AdhkarCopyOptionsSheet.tsx`) ───────────────

@Composable
fun AdhkarCopyOptionsSheet(
    dhikr: FfiDhikrEntry,
    backend: AdhkarBackend,
    onDismiss: () -> Unit,
    menuAnchor: MenuAnchorPoint? = null,
) {
    val context = LocalContext.current
    val haptic = LocalHapticFeedback.current

    AdaptiveAdhkarSheet(
        onDismiss = onDismiss,
        isMenuWidth = true,
        phoneHorizontalPadding = 16.dp,
        phoneBottomPadding = 40.dp,
        paneLabel = bayaanString("sheets:copy.optionsTitle"),
        menuAnchor = menuAnchor,
    ) {
        AdhkarCopyOptionsSheetContent(
            dhikr = dhikr,
            backend = backend,
            onCopyCommitted = { text ->
                val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                clipboard?.setPrimaryClip(ClipData.newPlainText("Bayaan Dhikr", text))
                AdhkarHaptics.lightTap(context, haptic)
                onDismiss()
            },
        )
    }
}

@Composable
fun AdhkarCopyOptionsSheetContent(
    dhikr: FfiDhikrEntry,
    backend: AdhkarBackend,
    onCopyCommitted: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    var copyArabic by remember(dhikr.id) { mutableStateOf(dhikr.arabic.isNotBlank()) }
    var copyTranslation by remember(dhikr.id) { mutableStateOf(false) }
    var copyTransliteration by remember(dhikr.id) { mutableStateOf(false) }

    val hasArabic = dhikr.arabic.isNotBlank()
    val hasTranslation = dhikr.translation.isNotBlank()
    val hasTransliteration = dhikr.transliteration.isNotBlank()
    val canCopy = (copyArabic && hasArabic) ||
        (copyTranslation && hasTranslation) ||
        (copyTransliteration && hasTransliteration)

    val title = bayaanString("sheets:copy.optionsTitle")
    val subtitle = bayaanString("sheets:copy.optionsSubtitle")
    val arabicLabel = bayaanString("sheets:copy.arabic")
    val translationLabel = bayaanString("common:terms.translation")
    val transliterationLabel = bayaanString("sheets:copy.transliteration")
    val copyBtnLabel = bayaanString("sheets:copy.copyToClipboard")

    Column(
        modifier = modifier
            .fillMaxWidth()
            .testTag("adhkar_copy_options_sheet"),
    ) {
        Text(
            text = title,
            style = Bayaan.type.style(size = 20f, weight = FontWeight.Bold),
            color = colors.text,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(modifier = Modifier.height(4.dp))
        Text(
            text = subtitle,
            style = Bayaan.type.style(size = 14f, weight = FontWeight.Normal),
            color = colors.textSecondary,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(modifier = Modifier.height(16.dp))

        Surface(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(14.dp),
            color = colors.text(0.04f),
            border = BorderStroke(1.dp, colors.text(0.06f)),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp),
            ) {
                CopyCheckboxRow(
                    label = arabicLabel,
                    checked = copyArabic,
                    enabled = hasArabic,
                    onToggle = { copyArabic = !copyArabic },
                    testTag = "copy_option_arabic",
                )
                HorizontalDivider(
                    thickness = Dp.Hairline,
                    color = colors.text(0.06f),
                )
                CopyCheckboxRow(
                    label = translationLabel,
                    checked = copyTranslation,
                    enabled = hasTranslation,
                    onToggle = { copyTranslation = !copyTranslation },
                    testTag = "copy_option_translation",
                )
                HorizontalDivider(
                    thickness = Dp.Hairline,
                    color = colors.text(0.06f),
                )
                CopyCheckboxRow(
                    label = transliterationLabel,
                    checked = copyTransliteration,
                    enabled = hasTransliteration,
                    onToggle = { copyTransliteration = !copyTransliteration },
                    testTag = "copy_option_transliteration",
                )
            }
        }

        Spacer(modifier = Modifier.height(16.dp))

        val copyBg = if (canCopy) colors.text else colors.textSecondary(0.20f)
        val copyFg = if (canCopy) colors.background else colors.textSecondary
        Surface(
            modifier = Modifier
                .fillMaxWidth()
                .testTag("copy_to_clipboard_button"),
            shape = RoundedCornerShape(12.dp),
            color = copyBg,
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(enabled = canCopy) {
                        val assembled = buildDhikrCopyPayload(
                            dhikr = dhikr,
                            backend = backend,
                            includeArabic = copyArabic,
                            includeTranslation = copyTranslation,
                            includeTransliteration = copyTransliteration,
                        )
                        if (assembled.isNotBlank()) {
                            onCopyCommitted(assembled)
                        }
                    }
                    .padding(vertical = 14.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(
                    imageVector = FeatherCopyVector,
                    contentDescription = null,
                    tint = copyFg,
                    modifier = Modifier.size(18.dp),
                )
                Text(
                    text = copyBtnLabel,
                    style = Bayaan.type.style(size = 15f, weight = FontWeight.SemiBold),
                    color = copyFg,
                )
            }
        }
    }
}

@Composable
private fun CopyCheckboxRow(
    label: String,
    checked: Boolean,
    enabled: Boolean,
    onToggle: () -> Unit,
    testTag: String,
) {
    val colors = Bayaan.colors
    val borderColor = when {
        !enabled -> colors.text(0.10f)
        checked -> colors.text
        else -> colors.text(0.20f)
    }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .alpha(if (enabled) 1f else 0.40f)
            .testTag(testTag)
            .toggleable(
                value = checked,
                enabled = enabled,
                role = Role.Checkbox,
                onValueChange = { onToggle() },
            )
            .padding(vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            modifier = Modifier
                .size(24.dp)
                .clip(RoundedCornerShape(6.dp))
                .background(if (checked) colors.text else Color.Transparent)
                .border(
                    width = 2.dp,
                    color = borderColor,
                    shape = RoundedCornerShape(6.dp),
                ),
            contentAlignment = Alignment.Center,
        ) {
            if (checked) {
                Icon(
                    imageVector = Icons.Rounded.Check,
                    contentDescription = null,
                    tint = colors.background,
                    modifier = Modifier.size(14.dp),
                )
            }
        }
        Text(
            text = label,
            style = Bayaan.type.style(size = 13.5f, weight = FontWeight.Medium),
            color = if (enabled) colors.text(0.85f) else colors.textSecondary,
        )
    }
}

/** Assembles clipboard text strictly using Rust `adhkarCopyText` & `adhkarTranslationCopyText`. */
internal fun buildDhikrCopyPayload(
    dhikr: FfiDhikrEntry,
    backend: AdhkarBackend,
    includeArabic: Boolean,
    includeTranslation: Boolean,
    includeTransliteration: Boolean,
): String {
    val parts = mutableListOf<String>()
    if (includeArabic && dhikr.arabic.isNotBlank()) {
        parts += runCatching { backend.copyText(dhikr.arabic) }.getOrDefault(dhikr.arabic)
    }
    if (includeTranslation && dhikr.translation.isNotBlank()) {
        parts += runCatching { backend.translationCopyText(dhikr.translation) }
            .getOrDefault(dhikr.translation)
    }
    if (includeTransliteration && dhikr.transliteration.isNotBlank()) {
        parts += runCatching { backend.copyText(dhikr.transliteration) }
            .getOrDefault(dhikr.transliteration)
    }
    return parts.joinToString("\n\n")
}
