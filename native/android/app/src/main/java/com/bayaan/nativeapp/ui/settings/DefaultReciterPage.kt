package com.bayaan.nativeapp.ui.settings

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.chooseDefaultReciter
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.ReciterRewayah
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.fieldPlaceholder
import com.bayaan.nativeapp.ui.components.textFieldLabel
import com.bayaan.nativeapp.ui.reciters.ReciterPortrait
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Production Default Reciter picker matching `develop-ref/app/(tabs)/(d.settings)/default-reciter.tsx`.
 *
 * - Filters strictly to reciters offering a complete 114-surah recitation.
 * - Uses Rust `BayaanEngine.rankReciters` for search ranking (zero duplicated Kotlin search).
 * - Persists selected reciter & rewayat ID strictly via [RustSettingsBridge.setDefaultReciter].
 * - Until a reciter is picked, shows the one [resolveDefaultReciter] falls back to, without saving it.
 */
@Composable
fun DefaultReciterPage(
    repository: BayaanRepository,
    bridge: RustSettingsBridge,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    hideBackButton: Boolean = false,
    engine: BayaanEngine? = null,
    ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
) {
    val context = LocalContext.current
    val resolvedEngine = engine ?: bridge.engineOrNull()
        ?: (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val bottomClearance = LocalFloatingChromeBottomPadding.current
    val settings by bridge.state.collectAsState()
    val prefs by repository.observePreferences().collectAsState()
    val isHydrated by repository.isHydrated.collectAsState()
    val focusManager = LocalFocusManager.current
    val isArabic = strings.language == LanguageCode.AR

    var allReciters by remember { mutableStateOf<List<Reciter>>(emptyList()) }
    var allCompleteReciters by remember { mutableStateOf<List<Reciter>>(emptyList()) }
    var filteredReciters by remember { mutableStateOf<List<Reciter>>(emptyList()) }
    var localizedRewayahByName by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    var loading by remember { mutableStateOf(true) }
    var searchQuery by remember { mutableStateOf("") }

    val pickedReciterId = settings.defaultReciterId?.takeIf { it.isNotBlank() }
        ?: prefs.reciterId.takeIf { it.isNotBlank() }

    LaunchedEffect(repository, resolvedEngine, isArabic, isHydrated) {
        loading = allCompleteReciters.isEmpty()
        val (reciters, rewayahLabels) = withContext(ioDispatcher) {
            val all = runCatching { repository.getReciters() }.getOrDefault(emptyList())
            val rawRewayahNames = all.mapNotNull { it.defaultRewayah()?.name }.distinct()
            val resolvedMap = rawRewayahNames.associateWith { rawName ->
                val resolved = runCatching { resolvedEngine?.resolveRewayahSlug(rawName) }.getOrNull()
                when {
                    resolved == null -> rawName
                    isArabic -> resolved.shortNameArabic.ifBlank { resolved.longNameArabic.ifBlank { rawName } }
                    else -> resolved.shortNameEn.ifBlank { resolved.longNameEn.ifBlank { rawName } }
                }
            }
            all to resolvedMap
        }
        val completeReciters = reciters.filter { reciter -> reciter.rewayat.any { it.isComplete() } }
        allReciters = reciters
        allCompleteReciters = completeReciters
        localizedRewayahByName = rewayahLabels
        if (searchQuery.isBlank()) {
            filteredReciters = completeReciters
        }
        // Without a catalogue there is nothing to show until the first-launch unpacking ends.
        loading = reciters.isEmpty() && !isHydrated
    }

    LaunchedEffect(searchQuery, allCompleteReciters, resolvedEngine, isArabic) {
        val trimmed = searchQuery.trim()
        if (trimmed.isEmpty()) {
            filteredReciters = allCompleteReciters
        } else {
            filteredReciters = withContext(ioDispatcher) {
                // Within these only: a better match without a complete Quran would keep out the rest.
                val rankedIds = runCatching {
                    resolvedEngine?.rankRecitersWithin(trimmed, allCompleteReciters.map { it.id })
                }.getOrNull()
                if (rankedIds != null) {
                    val byId = allCompleteReciters.associateBy { it.id }
                    rankedIds.mapNotNull { byId[it] }
                } else {
                    val needle = trimmed.lowercase()
                    allCompleteReciters.filter { r ->
                        r.name.lowercase().contains(needle) ||
                            (r.nameArabic?.contains(trimmed) == true)
                    }
                }
            }
        }
    }

    val currentReciter = remember(allReciters, pickedReciterId) {
        resolveDefaultReciter(allReciters, pickedReciterId)
    }

    SettingsSubPage(
        title = strings.get("settings:layout.defaultReciter"),
        onBack = onBack,
        hideBackButton = hideBackButton,
        scrollable = false,
        modifier = modifier.testTag("settings_default_reciter_page"),
    ) {
        LazyColumn(
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(bottom = bottomClearance + 28.dp),
        ) {
            // The card and the search field share one item: a card added above the list's first
            // item would start scrolled off screen.
            item(key = "header") {
                if (currentReciter != null) {
                    val displayName = currentReciter.localizedDisplayName(isArabic)
                    val defaultRewayah = currentReciter.defaultRewayah()
                    Spacer(Modifier.height(14.dp))
                    Surface(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp)
                            .testTag("default_reciter_current"),
                        shape = RoundedCornerShape(SettingsTokens.CardRadiusPhone),
                        color = SettingsTokens.cardFill(),
                        border = BorderStroke(1.25.dp, colors.text(0.22f)),
                        tonalElevation = 0.dp,
                    ) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(14.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            ReciterPortrait(
                                imageUrl = currentReciter.imageUrl,
                                displayName = displayName,
                                modifier = Modifier.size(72.dp).clearAndSetSemantics {},
                                reciterName = currentReciter.name,
                                shape = RoundedCornerShape(14.dp),
                                iconSize = 28.dp,
                            )
                            Spacer(Modifier.width(14.dp))
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = displayName,
                                    style = Bayaan.type.style(16f, FontWeight.SemiBold),
                                    color = colors.text,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                if (defaultRewayah != null) {
                                    Spacer(Modifier.height(3.dp))
                                    Text(
                                        text = localizedRewayahByName[defaultRewayah.name] ?: defaultRewayah.name,
                                        style = Bayaan.type.style(12.5f, FontWeight.Normal),
                                        color = colors.text(0.58f),
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                }
                            }
                            Icon(
                                imageVector = SettingsVectors.CheckCircle,
                                contentDescription = null,
                                tint = colors.readablePrimaryIcon,
                                modifier = Modifier.size(22.dp),
                            )
                        }
                    }
                }

                SettingsSectionHeader(strings.get("settings:defaultReciter.changeHeader"))
                Surface(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp),
                    shape = RoundedCornerShape(12.dp),
                    color = colors.text(0.06f),
                    border = SettingsTokens.cardBorder(),
                    tonalElevation = 0.dp,
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(
                            imageVector = BayaanMushafIcons.Search,
                            contentDescription = null,
                            tint = colors.text(0.50f),
                            modifier = Modifier.size(18.dp),
                        )
                        Spacer(Modifier.width(8.dp))
                        Box(modifier = Modifier.weight(1f)) {
                            if (searchQuery.isEmpty()) {
                                Text(
                                    text = strings.get("settings:defaultReciter.searchPlaceholder"),
                                    style = Bayaan.type.style(14.5f, FontWeight.Normal),
                                    color = colors.text(0.45f),
                                    modifier = Modifier.fieldPlaceholder(),
                                )
                            }
                            BasicTextField(
                                value = searchQuery,
                                onValueChange = { searchQuery = it },
                                singleLine = true,
                                textStyle = Bayaan.type.style(14.5f, FontWeight.Normal).copy(color = colors.text),
                                cursorBrush = SolidColor(colors.text),
                                keyboardOptions = KeyboardOptions(
                                    capitalization = KeyboardCapitalization.None,
                                    autoCorrectEnabled = false,
                                    imeAction = ImeAction.Search,
                                ),
                                keyboardActions = KeyboardActions(onSearch = { focusManager.clearFocus() }),
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .textFieldLabel(strings.get("settings:defaultReciter.searchPlaceholder"), searchQuery)
                                    .testTag("default_reciter_search_input"),
                            )
                        }
                        if (searchQuery.isNotEmpty()) {
                            IconButton(
                                onClick = { searchQuery = "" },
                                modifier = Modifier.size(24.dp),
                            ) {
                                Icon(
                                    imageVector = BayaanMushafIcons.Close,
                                    contentDescription = strings.get("common:actions.clear"),
                                    tint = colors.text(0.55f),
                                    modifier = Modifier.size(16.dp),
                                )
                            }
                        }
                    }
                }
                Text(
                    text = strings.get("settings:defaultReciter.completeOnly"),
                    style = Bayaan.type.style(12f, FontWeight.Normal),
                    color = colors.text(0.50f),
                    modifier = Modifier.padding(horizontal = 18.dp, vertical = 8.dp),
                )
            }

            if (loading) {
                item(key = "loading") {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(32.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(24.dp),
                            strokeWidth = 2.dp,
                            color = colors.text(0.65f),
                        )
                    }
                }
            } else if (filteredReciters.isEmpty()) {
                item(key = "empty") {
                    Text(
                        text = strings.get("settings:defaultReciter.noResults"),
                        style = Bayaan.type.style(14f, FontWeight.Medium),
                        color = colors.text(0.55f),
                        modifier = Modifier.padding(horizontal = 18.dp, vertical = 24.dp),
                    )
                }
            } else {
                itemsIndexed(
                    items = filteredReciters,
                    key = { _, reciter -> reciter.id },
                ) { idx, reciter ->
                    val isSelected = reciter.id == currentReciter?.id
                    val displayName = reciter.localizedDisplayName(isArabic)
                    val defaultRewayah = reciter.defaultRewayah()
                    val subtitle = if (reciter.rewayat.size > 1) {
                        strings.plural("home:reciterCard.rewayatAvailable", reciter.rewayat.size.toLong())
                    } else {
                        defaultRewayah?.let { localizedRewayahByName[it.name] ?: it.name }
                    }

                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp)
                            .clip(
                                when {
                                    filteredReciters.size == 1 -> RoundedCornerShape(SettingsTokens.CardRadiusPhone)
                                    idx == 0 -> RoundedCornerShape(
                                        topStart = SettingsTokens.CardRadiusPhone,
                                        topEnd = SettingsTokens.CardRadiusPhone,
                                    )
                                    idx == filteredReciters.lastIndex -> RoundedCornerShape(
                                        bottomStart = SettingsTokens.CardRadiusPhone,
                                        bottomEnd = SettingsTokens.CardRadiusPhone,
                                    )
                                    else -> RoundedCornerShape(0.dp)
                                },
                            )
                            .background(if (isSelected) colors.text(0.08f) else SettingsTokens.cardFill())
                            .selectable(selected = isSelected, role = Role.RadioButton) {
                                bridge.setDefaultReciter(reciter.id, defaultRewayah?.id)
                                if (!hideBackButton) {
                                    onBack()
                                }
                            }
                            .testTag("default_reciter_row_${reciter.id}"),
                    ) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 14.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            ReciterPortrait(
                                imageUrl = reciter.imageUrl,
                                displayName = displayName,
                                modifier = Modifier.size(42.dp).clearAndSetSemantics {},
                                reciterName = reciter.name,
                                shape = CircleShape,
                                iconSize = 20.dp,
                            )
                            Spacer(Modifier.width(12.dp))
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = displayName,
                                    style = Bayaan.type.style(14.5f, if (isSelected) FontWeight.SemiBold else FontWeight.Medium),
                                    color = colors.text,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                if (subtitle != null) {
                                    Text(
                                        text = subtitle,
                                        style = Bayaan.type.style(12f, FontWeight.Normal),
                                        color = colors.text(0.55f),
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                }
                            }
                            if (isSelected) {
                                Icon(
                                    imageVector = SettingsVectors.CheckCircle,
                                    contentDescription = null,
                                    tint = colors.readablePrimaryIcon,
                                    modifier = Modifier.size(20.dp),
                                )
                            }
                        }
                        if (idx < filteredReciters.lastIndex) {
                            GroupedDivider(insetStart = 68.dp)
                        }
                    }
                }
            }
        }
    }
}

private fun Reciter.localizedDisplayName(isArabic: Boolean): String =
    if (isArabic && !nameArabic.isNullOrBlank()) nameArabic else name

private fun ReciterRewayah.isComplete(): Boolean =
    surahTotal >= TOTAL_SURAHS || surahList.size >= TOTAL_SURAHS

private fun Reciter.hafsRewayah(): ReciterRewayah? = rewayat.firstOrNull { it.rewayahId == RewayahId.HAFS }

/** The rewayah a default reciter starts with: Hafs when he has it (`withHafsFirst`, `store/reciterStore.ts`). */
internal fun Reciter.defaultRewayah(): ReciterRewayah? =
    hafsRewayah() ?: rewayat.firstOrNull { it.isComplete() } ?: rewayat.firstOrNull()

/**
 * The default reciter for a picked id (`resolveDefaultReciter`, `store/reciterStore.ts`): the picked
 * reciter when he is listed, otherwise the built-in default, otherwise any Hafs reciter. Null while
 * the catalogue is empty. For display only: the fallback is never saved as a pick.
 */
internal fun resolveDefaultReciter(reciters: List<Reciter>, pickedId: String?): Reciter? =
    chooseDefaultReciter(
        pickedId = pickedId,
        byId = { id -> reciters.firstOrNull { it.id == id } },
        all = { reciters },
        hasHafs = { it.hafsRewayah() != null },
    )
