package com.bayaan.nativeapp.ui.settings

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiEditionInstallState
import com.bayaan.core.ffi.FfiTranslationCatalogEntry
import com.bayaan.nativeapp.core.model.DEFAULT_TRANSLATION_ID
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.fieldPlaceholder
import com.bayaan.nativeapp.ui.components.textFieldLabel
import com.bayaan.nativeapp.ui.theme.Bayaan

/** The authors of the bundled editions, which the catalogue does not carry (`types/translation.ts`). */
private val BUNDLED_AUTHORS = mapOf("clear-quran" to "Dr. Mustafa Khattab")

/** Search over name, author and language; an empty query matches everything (`matchesTranslationQuery`). */
internal fun matchesTranslationQuery(query: String, vararg fields: String): Boolean {
    val needle = query.trim().lowercase()
    return needle.isEmpty() || fields.any { it.lowercase().contains(needle) }
}

/** What the Translations tab lists under the search box. */
internal data class TranslationListing(
    /** Editions on the phone other than the active one, by title. */
    val available: List<FfiTranslationCatalogEntry>,
    /** Editions to download, by language code. */
    val remoteByLanguage: Map<String, List<FfiTranslationCatalogEntry>>,
)

/**
 * The editions [query] finds among [translations] (`store/translationPicker.ts`). [englishLanguageName] names a
 * language code in English, which is what a search for a language matches.
 */
internal fun translationListing(
    translations: List<FfiTranslationCatalogEntry>,
    installedIds: Set<String>,
    activeId: String?,
    query: String,
    englishLanguageName: (String) -> String,
    byTitle: Comparator<FfiTranslationCatalogEntry>,
): TranslationListing {
    val found = translations.filter {
        matchesTranslationQuery(
            query,
            it.englishName,
            it.name,
            BUNDLED_AUTHORS[it.identifier].orEmpty(),
            englishLanguageName(normalizeEditionLanguageCode(it.language)),
        )
    }
    val (installed, remote) = found.partition { isOnPhone(it, installedIds) }
    return TranslationListing(
        available = installed.filter { it.identifier != activeId }.sortedWith(byTitle),
        remoteByLanguage = remote.groupBy { normalizeEditionLanguageCode(it.language) }
            .mapValues { (_, group) -> group.sortedWith(byTitle) },
    )
}

/** The edition the reader shows: the chosen one when it is on the phone, else The Clear Quran. */
internal fun activeTranslationEntry(
    translations: List<FfiTranslationCatalogEntry>,
    installedIds: Set<String>,
    chosenId: String,
): FfiTranslationCatalogEntry? {
    val installed = translations.filter { isOnPhone(it, installedIds) }
    return installed.firstOrNull { it.identifier == chosenId }
        ?: installed.firstOrNull { it.identifier == DEFAULT_TRANSLATION_ID }
        ?: installed.firstOrNull()
}

private fun isOnPhone(entry: FfiTranslationCatalogEntry, installedIds: Set<String>): Boolean =
    entry.installState != FfiEditionInstallState.AVAILABLE || entry.identifier in installedIds

/**
 * The Translations tab (`components/screens/translations/TranslationsTab.tsx`): the active edition, the search box,
 * then the editions on the phone and the ones to download by language.
 */
@Composable
internal fun TranslationCatalogList(
    translations: List<FfiTranslationCatalogEntry>,
    /** Language codes in the order their groups are shown. */
    languageOrder: List<String>,
    installedIds: Set<String>,
    chosenId: String,
    deletableIds: Set<String>,
    query: String,
    onQueryChange: (String) -> Unit,
    languageFilter: String?,
    onLanguageFilter: (String?) -> Unit,
    languageName: (String) -> String,
    englishLanguageName: (String) -> String,
    byTitle: Comparator<FfiTranslationCatalogEntry>,
    row: @Composable (item: FfiTranslationCatalogEntry, isRemote: Boolean) -> Unit,
    onDelete: (FfiTranslationCatalogEntry) -> Unit,
    bottomPadding: Dp,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val activeEntry = activeTranslationEntry(translations, installedIds, chosenId)
    val listing = translationListing(
        translations = translations,
        installedIds = installedIds,
        activeId = activeEntry?.identifier,
        query = query,
        englishLanguageName = englishLanguageName,
        byTitle = byTitle,
    )
    val remoteCodes = languageOrder.filter { it in listing.remoteByLanguage }

    LazyColumn(
        modifier = modifier,
        contentPadding = PaddingValues(bottom = bottomPadding),
    ) {
        // The card and the search field share one item: a card added above the list's first item would start
        // scrolled off screen.
        item(key = "active_tr") {
            if (activeEntry != null) {
                CatalogHeader(strings.get("home:translations.activeTranslation"))
                ActiveEditionCard(
                    title = activeEntry.englishName.ifBlank { activeEntry.name },
                    language = languageName(activeEntry.language),
                    activeBadge = strings.get("home:translations.active"),
                    onDelete = if (activeEntry.identifier in deletableIds) {
                        { onDelete(activeEntry) }
                    } else {
                        null
                    },
                )
            }
            TranslationSearchField(query, onQueryChange)
        }

        if (listing.available.isNotEmpty()) {
            item(key = "available_tr") {
                CatalogHeader(strings.get("home:translations.available"))
                EditionCard(listing.available, { it.identifier }) { row(it, false) }
            }
        }

        val shownLanguage = languageFilter?.takeIf { it in remoteCodes }
        if (remoteCodes.size > 1) {
            item(key = "tr_lang_chips") {
                LanguageFilterStrip(
                    codes = remoteCodes,
                    allLabel = strings.get("home:search.all"),
                    selectedCode = shownLanguage,
                    displayName = languageName,
                    onSelect = onLanguageFilter,
                )
            }
        }

        remoteCodes.filter { shownLanguage == null || it == shownLanguage }.forEach { code ->
            val group = listing.remoteByLanguage[code] ?: return@forEach
            item(key = "remote_tr_$code") {
                LanguageHeader(languageName(code), strings.formatNumber(group.size))
                EditionCard(group, { it.identifier }) { row(it, true) }
            }
        }

        if (listing.available.isEmpty() && remoteCodes.isEmpty()) {
            item(key = "tr_empty") { EmptyCatalog(strings.get("home:translations.noTranslations")) }
        }
    }
}

/** `SearchInput.tsx` as the Translations tab draws it. */
@Composable
private fun TranslationSearchField(query: String, onQueryChange: (String) -> Unit) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val focusManager = LocalFocusManager.current
    val placeholder = strings.get("home:translations.searchTranslations")
    Surface(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = 16.dp, end = 16.dp, top = 12.dp),
        shape = RoundedCornerShape(12.dp),
        color = colors.text(0.04f),
        border = SettingsTokens.cardBorder(),
        tonalElevation = 0.dp,
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 40.dp)
                .padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(
                imageVector = BayaanMushafIcons.Search,
                contentDescription = null,
                tint = colors.text(0.25f),
                modifier = Modifier.size(16.dp),
            )
            Spacer(Modifier.width(8.dp))
            Box(modifier = Modifier.weight(1f)) {
                if (query.isEmpty()) {
                    Text(
                        text = placeholder,
                        style = Bayaan.type.style(14.5f, FontWeight.Medium),
                        color = colors.text(0.35f),
                        modifier = Modifier.fieldPlaceholder(),
                    )
                }
                BasicTextField(
                    value = query,
                    onValueChange = onQueryChange,
                    singleLine = true,
                    textStyle = Bayaan.type.style(14.5f, FontWeight.Medium).copy(color = colors.text),
                    cursorBrush = SolidColor(colors.text),
                    keyboardOptions = KeyboardOptions(
                        capitalization = KeyboardCapitalization.None,
                        autoCorrectEnabled = false,
                        imeAction = ImeAction.Search,
                    ),
                    keyboardActions = KeyboardActions(onSearch = { focusManager.clearFocus() }),
                    modifier = Modifier
                        .fillMaxWidth()
                        .textFieldLabel(placeholder, query)
                        .testTag("translations_search_input"),
                )
            }
            if (query.isNotEmpty()) {
                IconButton(onClick = { onQueryChange("") }, modifier = Modifier.size(32.dp)) {
                    Icon(
                        imageVector = BayaanMushafIcons.Close,
                        contentDescription = strings.get("common:actions.clear"),
                        tint = colors.text,
                        modifier = Modifier.size(16.dp),
                    )
                }
            }
        }
    }
}
