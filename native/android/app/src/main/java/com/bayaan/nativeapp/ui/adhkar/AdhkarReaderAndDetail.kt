package com.bayaan.nativeapp.ui.adhkar

import android.content.Context
import android.content.Intent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.VolumeOff
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.rounded.Bookmark
import androidx.compose.material.icons.rounded.BookmarkBorder
import androidx.compose.material.icons.rounded.ExpandLess
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.layoutId
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiAdhkarCategoryGroup
import com.bayaan.core.ffi.FfiAdhkarPlaybackMode
import com.bayaan.core.ffi.FfiAdhkarPlaybackSession
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiDhikrEntry
import com.bayaan.core.ffi.FfiPlayAllButtonState
import com.bayaan.core.ffi.FfiSuperCategoryAdhkar
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanPlural
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.io.File
import java.util.Locale
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch

/** Wide tablet threshold where Category Detail & Saved lists pair 2 cards per row (`DhikrCardRow.tsx:12`). */
private const val DHIKR_PAIRS_MIN_WIDTH_DP = 900

// ── Localized Adhkar Sub-Category Short Titles (`content:adhkarShortTitles.*`, 132 keys) ─

private fun normalizeAdhkarTitleLookupKey(raw: String): String =
    raw.trim()
        .replace('\u2019', '\'')
        .replace('\u2018', '\'')
        .lowercase(Locale.ROOT)

/**
 * Resolves a localized Adhkar subcategory short title via Rust `bayaan-i18n`
 * (`content:adhkarShortTitles.<key>`, mirroring `develop-ref/utils/adhkarUtils.ts:20-248` and iOS
 * `AdhkarLocalizedShortTitle`), with Rust `FfiAdhkarSuperCategory.arabicTitle` fallback for
 * `quranic-duas` & `names-of-allah` so **all 134 subcategories / 412 adhkar** render in Arabic
 * with zero English leaks in `LanguageCode.AR`.
 */
internal fun localizedAdhkarCategoryShortTitle(
    rawTitle: String,
    shortTitle: String,
    strings: BayaanStrings,
    categoryId: String? = null,
    superCategory: FfiAdhkarSuperCategory? = null,
    allCategories: Collection<FfiAdhkarSuperCategory> = emptyList(),
): String {
    val candidates = listOf(rawTitle, shortTitle)
    for (candidate in candidates) {
        val norm = normalizeAdhkarTitleLookupKey(candidate)
        if (norm.isEmpty()) continue
        val key = ADHKAR_SHORT_TITLE_KEYS[norm] ?: continue
        val fullKey = "content:adhkarShortTitles.$key"
        val translated = strings.get(fullKey, fallback = "")
        if (translated.isNotBlank() && translated != fullKey) {
            return translated
        }
    }
    if (strings.isRtl) {
        val normCategoryId = categoryId?.trim()?.takeIf { it.isNotEmpty() }
        val normRaw = normalizeAdhkarTitleLookupKey(rawTitle)
        val normShort = normalizeAdhkarTitleLookupKey(shortTitle)
        val matchedSuper = sequenceOf(superCategory)
            .filterNotNull()
            .plus(allCategories.asSequence())
            .firstOrNull { cat ->
                (normCategoryId != null && (cat.id == normCategoryId || (cat.categoryIds.size == 1 && normCategoryId in cat.categoryIds))) ||
                    normalizeAdhkarTitleLookupKey(cat.title) == normRaw ||
                    normalizeAdhkarTitleLookupKey(cat.title) == normShort
            }
        if (matchedSuper != null && matchedSuper.arabicTitle.isNotBlank()) {
            return matchedSuper.arabicTitle
        }
    }
    return shortTitle.ifBlank { rawTitle }
}

private val ADHKAR_SHORT_TITLE_KEYS: Map<String, String> = mapOf(
    "a dinner guest's invocation for his host" to "forHost",
    "after backbiting" to "afterBackbiting",
    "after burial" to "afterBurial",
    "after eating" to "afterEating",
    "after prayer" to "afterPrayer",
    "after rain" to "afterRain",
    "after sinning" to "afterSinning",
    "after witr" to "afterWitr",
    "after wudu" to "afterWudu",
    "against bad omens" to "againstBadOmens",
    "against dajjal" to "againstDajjal",
    "against distraction" to "againstDistraction",
    "against enemy" to "againstEnemy",
    "against oppression" to "againstOppression",
    "against shaytan" to "againstShaytan",
    "anger" to "anger",
    "anguish" to "anguish",
    "animals calling" to "animalsCalling",
    "at black stone" to "atBlackStone",
    "at muzdalifah" to "atMuzdalifah",
    "avoiding evil eye" to "avoidingEvilEye",
    "bad dreams" to "badDreams",
    "before eating" to "beforeEating",
    "before intimacy" to "beforeIntimacy",
    "before salam" to "beforeSalam",
    "before sleep" to "beforeSleep",
    "before wudu" to "beforeWudu",
    "being praised" to "beingPraised",
    "between corners" to "betweenCorners",
    "between prostrations" to "betweenProstrations",
    "breaking fast" to "breakingFast",
    "child janazah" to "childJanazah",
    "closing eyes" to "closingEyes",
    "community etiquette" to "communityEtiquette",
    "complimenting clothes" to "complimentingClothes",
    "condolences" to "condolences",
    "congratulations for new parents and how they should respond" to "newParents",
    "day of arafat" to "dayOfArafat",
    "declining food" to "decliningFood",
    "difficulty" to "difficulty",
    "disappointment" to "disappointment",
    "dog barking" to "dogBarking",
    "doubt in faith" to "doubtInFaith",
    "drought" to "drought",
    "during journey" to "duringJourney",
    "during ruku" to "duringRuku",
    "during sujood" to "duringSujood",
    "entering home" to "enteringHome",
    "entering market" to "enteringMarket",
    "entering mosque" to "enteringMosque",
    "entering restroom" to "enteringRestroom",
    "entering town" to "enteringTown",
    "excellence of dhikr" to "excellenceOfDhikr",
    "excellence of salawat" to "excellenceOfSalawat",
    "fear" to "fear",
    "fear of harm" to "fearOfHarm",
    "fear of shirk" to "fearOfShirk",
    "fear of sleep" to "fearOfSleep",
    "first fruits" to "firstFruits",
    "foiling shaytan" to "foilingShaytan",
    "for dying person" to "forDyingPerson",
    "for groom" to "forGroom",
    "for host" to "forHost",
    "for traveler" to "forTraveler",
    "getting dressed" to "gettingDressed",
    "giving salam" to "givingSalam",
    "glorifying allah" to "glorifyingAllah",
    "glorifying and magnifying allah on the journey" to "duringJourney",
    "going to mosque" to "goingToMosque",
    "good news" to "goodNews",
    "good or bad news" to "goodOrBadNews",
    "hearing adhan" to "hearingAdhan",
    "how a muslim should praise another muslim" to "praisingOthers",
    "how the prophet glorified allah" to "glorifyingAllah",
    "how to recite blessings on the prophet after the tashahhud" to "salawatInPrayer",
    "how to reply to a disbeliever if he says salam to you" to "respondingToSalam",
    "how to seek allah's protection for children" to "protectingChildren",
    "iftar invitation" to "iftarInvitation",
    "in gatherings" to "inGatherings",
    "invocation (upon receipt of the loan) for someone who lends you money" to "receivingLoan",
    "invocation against an enemy" to "againstEnemy",
    "invocation against evil portent" to "againstBadOmens",
    "invocation against the distractions of satan during the prayer and recitation of the quran" to "againstDistraction",
    "invocation for a family who invites you to break your fast with them" to "iftarInvitation",
    "invocation for a layover (stopping along the way) on the journey" to "travelStop",
    "invocation for allah's protection from the false messiah" to "againstDajjal",
    "invocation for anger" to "anger",
    "invocation for at-tashahhud (sitting in prayer)" to "tashahhud",
    "invocation for closing the eyes of the dead" to "closingEyes",
    "invocation for entering a market" to "enteringMarket",
    "invocation for entering a town or city" to "enteringTown",
    "invocation for entering the mosque" to "enteringMosque",
    "invocation for entering the restroom" to "enteringRestroom",
    "invocation for fear of shirk" to "fearOfShirk",
    "invocation for going to the mosque" to "goingToMosque",
    "invocation for leaving the mosque" to "leavingMosque",
    "invocation for leaving the restroom" to "leavingRestroom",
    "invocation for riding in a vehicle or on an animal" to "ridingVehicle",
    "invocation for sighting the new moon" to "newMoon",
    "invocation for sneezing" to "sneezing",
    "invocation for someone who does good to you" to "thankingOthers",
    "invocation for someone who gives you drink or offers it to you" to "offeredDrink",
    "invocation for someone who offers you a share of his wealth" to "offeredWealth",
    "invocation for someone who offers you food when you are fasting, which you decline" to "decliningFood",
    "invocation for someone who says: may allah forgive you" to "receivingForgiveness",
    "invocation for someone who tells you i love you for the sake of allah" to "loveForAllah",
    "invocation for someone who tells you: may allah bless you" to "receivingBlessing",
    "invocation for someone you have spoken ill to" to "afterBackbiting",
    "invocation for the bereaved" to "condolences",
    "invocation for the groom" to "forGroom",
    "invocation for the withholding of the rain" to "drought",
    "invocation for traveling" to "startingTravel",
    "invocation for visiting the graves" to "visitingGraves",
    "invocation for when it rains" to "whenRaining",
    "invocation for when it thunder" to "thunder",
    "invocation for when something you dislike happens, or for when you fail to achieve what you attempt to do" to "disappointment",
    "invocation for when tragedy strikes" to "tragedy",
    "invocation for when you find something becoming difficult for you" to "difficulty",
    "invocation for when you see the first dates of the season" to "firstFruits",
    "invocation for when your vehicle or mount begins to fail" to "vehicleTrouble",
    "invocation to be recited after burying the dead" to "afterBurial",
    "invocation to be recited before intercourse" to "beforeIntimacy",
    "invocation to be recited between the yemenite corner and the black stone" to "betweenCorners",
    "invocation to be recited on the day of arafat" to "dayOfArafat",
    "invocation to be recited when placing the dead in his grave" to "placingInGrave",
    "invocation to be recited while standing at safa and marwah" to "safaAndMarwah",
    "invocation to say if you stir in the night" to "stirringAtNight",
    "invocation upon hearing a dog barking in the night" to "dogBarking",
    "invocation upon hearing the cock's crow or the bray of a donkey" to "animalsCalling",
    "invocation when getting dressed" to "gettingDressed",
    "invocation when putting on new clothes" to "newClothes",
    "invocations after eating" to "afterEating",
    "invocations after the final tash-ahhud and before ending the prayer" to "beforeSalam",
    "invocations against the devil and his promptings" to "againstShaytan",
    "invocations against the oppression of rulers" to "againstOppression",
    "invocations before eating" to "beforeEating",
    "invocations during ruki' (bowing in prayer)" to "duringRuku",
    "invocations during sujood" to "duringSujood",
    "invocations for a child in the funeral prayer" to "childJanazah",
    "invocations for anguish" to "anguish",
    "invocations for breaking the fast" to "breakingFast",
    "invocations for if you are stricken by in your faith" to "doubtInFaith",
    "invocations for qunut in the witr prayer" to "qunut",
    "invocations for rising from the ruki'" to "risingFromRuku",
    "invocations for sitting between two prostrations" to "betweenProstrations",
    "invocations for someone who has put on new clothes" to "complimentingClothes",
    "invocations for the beginning of the prayer" to "openingPrayer",
    "invocations for the dead in the funeral prayer" to "janazahPrayer",
    "invocations for the setting of a debt" to "settlingDebt",
    "invocations for visiting the sick" to "visitingSick",
    "invocations for when the wind blows" to "windBlowing",
    "invocations for when you meet an adversary or a powerful ruler." to "meetingAdversary",
    "invocations in times of worry and grief" to "worryAndGrief",
    "invocations of the terminal ill" to "terminalIllness",
    "istighfar" to "istighfar",
    "istikharah" to "istikharah",
    "istikharah (seeking allah's counsel)" to "istikharah",
    "janazah prayer" to "janazahPrayer",
    "leaving behind" to "leavingBehind",
    "leaving gathering" to "leavingGathering",
    "leaving home" to "leavingHome",
    "leaving mosque" to "leavingMosque",
    "leaving restroom" to "leavingRestroom",
    "love for allah" to "loveForAllah",
    "meeting adversary" to "meetingAdversary",
    "morning & evening" to "morningAndEvening",
    "new clothes" to "newClothes",
    "new moon" to "newMoon",
    "new parents" to "newParents",
    "offered drink" to "offeredDrink",
    "offered wealth" to "offeredWealth",
    "opening prayer" to "openingPrayer",
    "others sneezing" to "othersSneezing",
    "pain" to "pain",
    "placing in grave" to "placingInGrave",
    "praising others" to "praisingOthers",
    "protecting children" to "protectingChildren",
    "qunut" to "qunut",
    "receiving blessing" to "receivingBlessing",
    "receiving forgiveness" to "receivingForgiveness",
    "receiving loan" to "receivingLoan",
    "repentance and seeking forgiveness" to "istighfar",
    "responding to salam" to "respondingToSalam",
    "returning home" to "returningHome",
    "reward of visiting" to "rewardOfVisiting",
    "riding vehicle" to "ridingVehicle",
    "rising from ruku" to "risingFromRuku",
    "rudeness while fasting" to "rudenessWhileFasting",
    "safa & marwah" to "safaAndMarwah",
    "salawat in prayer" to "salawatInPrayer",
    "saying allahu akbar when passing the black stone" to "atBlackStone",
    "saying allahu akbar while stoning the three pillars at mina" to "stoningJamarat",
    "seeing misfortune" to "seeingMisfortune",
    "seeking rain" to "seekingRain",
    "settling debt" to "settlingDebt",
    "slaughtering" to "slaughtering",
    "sneezing" to "sneezing",
    "some invocations for rain" to "seekingRain",
    "spreading the greetings of salam (peace)" to "givingSalam",
    "starting travel" to "startingTravel",
    "stirring at night" to "stirringAtNight",
    "stoning jamarat" to "stoningJamarat",
    "sujood tilawah" to "sujoodTilawah",
    "supplication after it rains" to "afterRain",
    "supplication to be recited at the sacred area of muzdalifah" to "atMuzdalifah",
    "supplications for prostrating due to recitation of the qur'an" to "sujoodTilawah",
    "supplications for when you wake up" to "wakingUp",
    "surprise" to "surprise",
    "talbiyah" to "talbiyah",
    "tashahhud" to "tashahhud",
    "terminal illness" to "terminalIllness",
    "thanking others" to "thankingOthers",
    "the excellence of asking for allah's blessings upon the prophet pbuh" to "excellenceOfSalawat",
    "the excellence of remembering allah" to "excellenceOfDhikr",
    "the expiation of assembly - kaffaratul-majlis" to "leavingGathering",
    "the groom's supplication on the wedding night or when buying an animal" to "weddingNight",
    "the pilgrim's announcement of his arrival for hajj or umrah" to "talbiyah",
    "the resident's invocations for the traveler" to "forTraveler",
    "the reward for visiting the sick" to "rewardOfVisiting",
    "the traveler's invocation at dawn" to "travelerAtDawn",
    "the traveler's invocation for the one he leaves behind" to "leavingBehind",
    "thunder" to "thunder",
    "tragedy" to "tragedy",
    "travel stop" to "travelStop",
    "traveler at dawn" to "travelerAtDawn",
    "types of goodness and good etiquette for community life" to "communityEtiquette",
    "undressing" to "undressing",
    "vehicle trouble" to "vehicleTrouble",
    "visiting graves" to "visitingGraves",
    "visiting sick" to "visitingSick",
    "waking up" to "wakingUp",
    "wedding night" to "weddingNight",
    "what a muslim should say when he is praised" to "beingPraised",
    "what to do if you have a bad dream or nightmare" to "badDreams",
    "what to encourage the dying person to say" to "forDyingPerson",
    "what to say after completing the prayer" to "afterPrayer",
    "what to say and do if you commit a sin" to "afterSinning",
    "what to say before performing ablution" to "beforeWudu",
    "what to say before sleeping" to "beforeSleep",
    "what to say if something happens to please you or to displease you" to "goodOrBadNews",
    "what to say if you are afraid to go to sleep or feel lonely and depressed" to "fearOfSleep",
    "what to say if you fear people may harm you" to "fearOfHarm",
    "what to say if you see someone afflicted by misfortune" to "seeingMisfortune",
    "what to say immediately following the witr prayer" to "afterWitr",
    "what to say to foil the devil's plots" to "foilingShaytan",
    "what to say to the disbeliever if he sneezes and praises allah" to "othersSneezing",
    "what to say upon completing ablution" to "afterWudu",
    "what to say upon hearing the athan (call to prayer)" to "hearingAdhan",
    "what to say upon returning from a journey" to "returningHome",
    "what to say when entering the home" to "enteringHome",
    "what to say when leaving the home" to "leavingHome",
    "what to say when slaughtering or sacrificing an animal" to "slaughtering",
    "what to say when something that pleases you happens" to "goodNews",
    "what to say when surprised or startled" to "surprise",
    "what to say when undressing" to "undressing",
    "what to say when you are fasting and someone is rude to you" to "rudenessWhileFasting",
    "what to say when you fear you may afflict something with the evil eye" to "avoidingEvilEye",
    "what to say when you feel a pain in your body" to "pain",
    "what to say when you feel frightened" to "fear",
    "what to say while sitting in an assembly" to "inGatherings",
    "when raining" to "whenRaining",
    "wind blowing" to "windBlowing",
    "words of remembrance for morning and evening" to "morningAndEvening",
    "worry & grief" to "worryAndGrief",
)

// ── Shared Top Navigation Bar ─────────────────────────────────────────────────

@Composable
internal fun AdhkarTopBar(
    title: String,
    subtitle: String? = null,
    onBack: () -> Unit,
    centerTitle: Boolean = false,
    trailing: @Composable (() -> Unit)? = null,
) {
    val colors = Bayaan.colors
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val backLabel = bayaanString("common:actions.back")

    if (centerTitle) {
        // True screen-centered header layout (`headerTitleAlign: 'center'` in `[superId]/index.tsx:533`
        // & `[dhikrId].tsx:321`): places the title at exact horizontal screen center whenever it fits
        // between the leading back button and asymmetric trailing actions (`Share` + `Play All`),
        // and gracefully constrains/ellipsizes long titles so icons never overlap.
        Layout(
            modifier = Modifier
                .fillMaxWidth()
                .statusBarsPadding()
                .padding(horizontal = 8.dp, vertical = 8.dp),
            content = {
                IconButton(
                    onClick = onBack,
                    modifier = Modifier
                        .layoutId("leading")
                        .testTag("adhkar_back_button"),
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.ChevronLeft,
                        contentDescription = backLabel,
                        tint = colors.text,
                        modifier = Modifier
                            .size(24.dp)
                            .graphicsLayer { scaleX = if (isRtl) -1f else 1f },
                    )
                }

                Column(
                    modifier = Modifier
                        .layoutId("title")
                        .testTag("adhkar_top_bar_title_container"),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(
                        text = title,
                        style = Bayaan.type.style(
                            size = 16f,
                            weight = FontWeight.SemiBold,
                        ),
                        color = colors.text,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.testTag("adhkar_top_bar_title"),
                    )
                    if (!subtitle.isNullOrBlank()) {
                        Spacer(modifier = Modifier.height(2.dp))
                        Text(
                            text = subtitle,
                            style = Bayaan.type.style(size = 12f, weight = FontWeight.Normal),
                            color = colors.textSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            textAlign = TextAlign.Center,
                            modifier = Modifier.testTag("adhkar_top_bar_subtitle"),
                        )
                    }
                }

                if (trailing != null) {
                    Row(
                        modifier = Modifier.layoutId("trailing"),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        trailing()
                    }
                }
            },
        ) { measurables, constraints ->
            val loose = constraints.copy(minWidth = 0, minHeight = 0)
            val leadingPlaceable = measurables.first { it.layoutId == "leading" }.measure(loose)
            val trailingPlaceable = measurables.firstOrNull { it.layoutId == "trailing" }?.measure(loose)
            val trailingWidth = trailingPlaceable?.width ?: 0
            val gapPx = 6.dp.roundToPx()
            val totalWidth = constraints.maxWidth
            val availableBetween = (totalWidth - leadingPlaceable.width - trailingWidth - gapPx * 2)
                .coerceAtLeast(0)
            val titlePlaceable = measurables.first { it.layoutId == "title" }.measure(
                loose.copy(maxWidth = availableBetween),
            )
            val barHeight = maxOf(
                leadingPlaceable.height,
                titlePlaceable.height,
                trailingPlaceable?.height ?: 0,
            )
            layout(totalWidth, barHeight) {
                leadingPlaceable.placeRelative(
                    x = 0,
                    y = (barHeight - leadingPlaceable.height) / 2,
                )
                trailingPlaceable?.placeRelative(
                    x = totalWidth - trailingPlaceable.width,
                    y = (barHeight - trailingPlaceable.height) / 2,
                )
                val minTitleStart = leadingPlaceable.width + gapPx
                val maxTitleStart = (totalWidth - trailingWidth - gapPx - titlePlaceable.width)
                    .coerceAtLeast(minTitleStart)
                val idealCenteredStart = (totalWidth - titlePlaceable.width) / 2
                val titleStart = idealCenteredStart.coerceIn(minTitleStart, maxTitleStart)
                titlePlaceable.placeRelative(
                    x = titleStart,
                    y = (barHeight - titlePlaceable.height) / 2,
                )
            }
        }
        return
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .statusBarsPadding()
            .padding(horizontal = 8.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        IconButton(
            onClick = onBack,
            modifier = Modifier.testTag("adhkar_back_button"),
        ) {
            BayaanIconImage(
                icon = BayaanIcon.ChevronLeft,
                contentDescription = backLabel,
                tint = colors.text,
                modifier = Modifier
                    .size(24.dp)
                    .graphicsLayer { scaleX = if (isRtl) -1f else 1f },
            )
        }

        Column(
            modifier = Modifier
                .weight(1f)
                .padding(horizontal = 6.dp),
            horizontalAlignment = Alignment.Start,
        ) {
            Text(
                text = title,
                style = Bayaan.type.style(
                    size = 18f,
                    weight = FontWeight.SemiBold,
                ),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.Start,
                modifier = Modifier.testTag("adhkar_top_bar_title"),
            )
            if (!subtitle.isNullOrBlank()) {
                Spacer(modifier = Modifier.height(2.dp))
                Text(
                    text = subtitle,
                    style = Bayaan.type.style(size = 12f, weight = FontWeight.Normal),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    textAlign = TextAlign.Start,
                    modifier = Modifier.testTag("adhkar_top_bar_subtitle"),
                )
            }
        }

        if (trailing != null) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                trailing()
            }
        }
    }
}

// ── 1. Inline Audio Controls (`AdhkarAudioControls.tsx`) ──────────────────────

@Composable
fun AdhkarAudioControls(
    dhikr: FfiDhikrEntry,
    listId: String,
    session: FfiAdhkarPlaybackSession?,
    playerState: PlayerUiState,
    repeatSingle: Boolean,
    isBookmarked: Boolean,
    onPlayPause: () -> Unit,
    onToggleRepeat: () -> Unit,
    onSeekMs: (Long) -> Unit,
    onCopy: () -> Unit,
    onToggleBookmark: () -> Unit,
    onShare: () -> Unit,
    onOpenLayout: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val hasAudio = !dhikr.audioFile.isNullOrBlank() || !dhikr.audioUrl.isNullOrBlank()
    val isCurrentCard = session != null &&
        session.listId == listId &&
        session.items.getOrNull(session.index.toInt())?.dhikrId == dhikr.id
    val isPlayAllSession = session != null &&
        session.listId == listId &&
        session.mode == FfiAdhkarPlaybackMode.ALL
    val isPlaying = isCurrentCard &&
        session?.status == FfiAdhkarPlaybackStatus.PLAYING &&
        (playerState.activeSource == null || playerState.activeSource == AudioSourceKind.ADHKAR)
    val isLoading = isCurrentCard &&
        session?.status == FfiAdhkarPlaybackStatus.LOADING &&
        (playerState.activeSource == null || playerState.activeSource == AudioSourceKind.ADHKAR)
    val isLiveTrack = isCurrentCard &&
        playerState.activeSource == AudioSourceKind.ADHKAR &&
        playerState.currentTrack?.id == "adhkar:${dhikr.id}"

    // Fallback to persisted session position/duration when the clip is restored or paused behind
    // another audio source (`adhkarPlaybackEngine.ts:144-162`).
    val savedDurationMs = if (isCurrentCard) {
        ((session?.durationSec ?: 0.0) * 1_000.0).toLong().coerceAtLeast(0L)
    } else {
        0L
    }
    val savedPositionMs = if (isCurrentCard) {
        ((session?.positionSec ?: 0.0) * 1_000.0).toLong().coerceAtLeast(0L)
    } else {
        0L
    }
    val durationMs = when {
        isLiveTrack && playerState.durationMs > 0L -> playerState.durationMs
        isCurrentCard && savedDurationMs > 0L -> savedDurationMs
        else -> 0L
    }
    val positionMs = when {
        isLiveTrack && (playerState.durationMs > 0L || playerState.positionMs > 0L) ->
            playerState.positionMs.coerceIn(0L, durationMs.coerceAtLeast(1L))
        isCurrentCard -> savedPositionMs.coerceIn(0L, durationMs.coerceAtLeast(1L))
        else -> 0L
    }
    val liveProgress = if (durationMs > 0L) (positionMs.toFloat() / durationMs.toFloat()).coerceIn(0f, 1f) else 0f

    var dragging by remember(dhikr.id) { mutableStateOf(false) }
    var dragFraction by remember(dhikr.id) { mutableFloatStateOf(0f) }

    val playA11y = bayaanString("player:adhkar.a11y.playAudio")
    val pauseA11y = bayaanString("player:adhkar.a11y.pauseAudio")
    val repeatA11y = bayaanString(
        if (repeatSingle) "player:adhkar.a11y.disableRepeat" else "player:adhkar.a11y.enableRepeat",
    )
    val copyA11y = bayaanString("player:adhkar.a11y.copyArabic")
    val bookmarkA11y = bayaanString(
        if (isBookmarked) "player:adhkar.a11y.removeBookmark" else "player:adhkar.a11y.addBookmark",
    )
    val shareA11y = bayaanString("player:adhkar.a11y.shareDhikr")
    val layoutA11y = bayaanString("player:adhkar.a11y.layoutSettings")

    Column(
        modifier = modifier
            .fillMaxWidth()
            .testTag("adhkar_audio_controls_${dhikr.id}"),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        // Fixed-height forced-LTR 40dp scrubber row whenever the dhikr has audio so cards never jump vertically (`AdhkarAudioControls.tsx:215-235`)
        if (hasAudio) {
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(40.dp)
                        .padding(horizontal = 16.dp)
                        .testTag("adhkar_progress_row_${dhikr.id}"),
                    contentAlignment = Alignment.Center,
                ) {
                    Slider(
                        value = if (isCurrentCard) {
                            if (dragging) dragFraction else liveProgress
                        } else {
                            0f
                        },
                        onValueChange = { value ->
                            dragging = true
                            dragFraction = value
                        },
                        onValueChangeFinished = {
                            dragging = false
                            if (isCurrentCard && durationMs > 0L) {
                                onSeekMs((dragFraction * durationMs).toLong())
                            }
                        },
                        enabled = isCurrentCard && durationMs > 0L,
                        colors = SliderDefaults.colors(
                            thumbColor = colors.text,
                            activeTrackColor = colors.text,
                            inactiveTrackColor = colors.text(0.30f),
                            disabledThumbColor = colors.text(0.25f),
                            disabledActiveTrackColor = colors.text(0.25f),
                            disabledInactiveTrackColor = colors.text(0.22f),
                        ),
                        modifier = Modifier
                            .fillMaxWidth()
                            .testTag("adhkar_progress_slider_${dhikr.id}"),
                    )
                }
            }
            Spacer(modifier = Modifier.height(8.dp))
        }

        // Centered action row
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            // Play / Pause button (36x36, 10dp radius) or disabled VolumeOff placeholder
            if (hasAudio) {
                val activePlay = isPlaying || isLoading
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(if (activePlay) colors.text else colors.text(0.08f))
                        .testTag("adhkar_card_play_button")
                        .semantics {
                            role = Role.Button
                            contentDescription = if (activePlay) pauseA11y else playA11y
                        }
                        .clickable(onClick = onPlayPause),
                    contentAlignment = Alignment.Center,
                ) {
                    if (isLoading) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(16.dp),
                            strokeWidth = 2.dp,
                            color = colors.background,
                        )
                    } else {
                        BayaanIconImage(
                            icon = if (isPlaying) BayaanIcon.Pause else BayaanIcon.Play,
                            contentDescription = null,
                            tint = if (activePlay) colors.background else colors.text,
                            modifier = Modifier.size(16.dp),
                        )
                    }
                }
            } else {
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(colors.text(0.04f))
                        .alpha(0.40f)
                        .testTag("adhkar_card_no_audio"),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Rounded.VolumeOff,
                        contentDescription = null,
                        tint = colors.textSecondary,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }

            // Single-card repeat toggle (STRICTLY hidden during Play-All mode!)
            if (hasAudio && !isPlayAllSession) {
                ActionIconPill(
                    active = repeatSingle,
                    contentDescription = repeatA11y,
                    testTag = "adhkar_repeat_button",
                    onClick = onToggleRepeat,
                ) { tint ->
                    BayaanIconImage(
                        icon = if (repeatSingle) BayaanIcon.RepeatOne else BayaanIcon.Repeat,
                        contentDescription = null,
                        tint = tint,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }

            // Copy (crisp 100%-alpha Feather copy vector matching `AdhkarAudioControls.tsx:299`)
            ActionIconPill(
                active = false,
                contentDescription = copyA11y,
                testTag = "adhkar_copy_button",
                onClick = onCopy,
            ) { tint ->
                Icon(
                    imageVector = FeatherCopyVector,
                    contentDescription = null,
                    tint = tint,
                    modifier = Modifier.size(18.dp),
                )
            }

            // Bookmark (Saved Adhkar)
            ActionIconPill(
                active = isBookmarked,
                contentDescription = bookmarkA11y,
                testTag = "adhkar_bookmark_button",
                onClick = onToggleBookmark,
            ) { tint ->
                Icon(
                    imageVector = if (isBookmarked) Icons.Rounded.Bookmark else Icons.Rounded.BookmarkBorder,
                    contentDescription = null,
                    tint = tint,
                    modifier = Modifier.size(18.dp),
                )
            }

            // Share text
            ActionIconPill(
                active = false,
                contentDescription = shareA11y,
                testTag = "adhkar_share_button",
                onClick = onShare,
            ) { tint ->
                BayaanIconImage(
                    icon = BayaanIcon.Share,
                    contentDescription = null,
                    tint = tint,
                    modifier = Modifier.size(18.dp),
                )
            }

            // Layout settings
            ActionIconPill(
                active = false,
                contentDescription = layoutA11y,
                testTag = "adhkar_layout_button",
                onClick = onOpenLayout,
            ) { tint ->
                Icon(
                    imageVector = Icons.Rounded.Tune,
                    contentDescription = null,
                    tint = tint,
                    modifier = Modifier.size(18.dp),
                )
            }
        }
    }
}

@Composable
private fun ActionIconPill(
    active: Boolean,
    contentDescription: String,
    testTag: String,
    onClick: () -> Unit,
    icon: @Composable (tint: androidx.compose.ui.graphics.Color) -> Unit,
) {
    val colors = Bayaan.colors
    val bg = if (active) colors.text else colors.text(0.06f)
    val fg = if (active) colors.background else colors.textSecondary
    Box(
        modifier = Modifier
            .size(36.dp)
            .clip(RoundedCornerShape(10.dp))
            .background(bg)
            .testTag(testTag)
            .semantics {
                role = Role.Button
                this.contentDescription = contentDescription
            }
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        icon(fg)
    }
}

// ── 2. Category Detail Screen (`app/(tabs)/(a.home)/adhkar/[superId]/index.tsx`) ─

private sealed interface DetailListRow {
    val key: String

    data class Header(
        override val key: String,
        val shortTitle: String,
    ) : DetailListRow

    data class SingleCard(
        override val key: String,
        val dhikr: FfiDhikrEntry,
        val globalIndex: Int,
        val sectionTitle: String,
    ) : DetailListRow

    data class PairedCards(
        override val key: String,
        val left: FfiDhikrEntry,
        val leftIndex: Int,
        val right: FfiDhikrEntry?,
        val rightIndex: Int?,
        val sectionTitle: String,
    ) : DetailListRow
}

@Composable
fun AdhkarCategoryDetailScreen(
    bundle: FfiSuperCategoryAdhkar,
    uiState: AdhkarUiState,
    store: AdhkarStore,
    assetsRootDir: File?,
    onBack: () -> Unit,
    onOpenDhikr: (dhikrId: String) -> Unit,
    modifier: Modifier = Modifier,
    focusDhikrId: String? = null,
) {
    val colors = Bayaan.colors
    val context = LocalContext.current
    val strings = LocalBayaanStrings.current
    val isArabicUi = strings.language == LanguageCode.AR
    val config = LocalConfiguration.current
    val scope = rememberCoroutineScope()

    val superCategory = bundle.superCategory
    val title = if (isArabicUi && superCategory.arabicTitle.isNotBlank()) {
        superCategory.arabicTitle
    } else {
        superCategory.title
    }
    val isMultiCategory = bundle.categoryGroups.size > 1
    val bottomChrome = LocalFloatingChromeBottomPadding.current
    val usePairedRows = config.screenWidthDp >= DHIKR_PAIRS_MIN_WIDTH_DP
    val horizontalPad: Dp = if (usePairedRows) {
        if (config.screenWidthDp >= 1280) 40.dp else 32.dp
    } else {
        16.dp
    }
    val rowGap: Dp = if (usePairedRows) {
        if (config.screenWidthDp >= 1280) 24.dp else 20.dp
    } else {
        20.dp
    }

    val rows = remember(bundle, usePairedRows, strings, uiState.allCategories) {
        buildCategoryDetailRows(
            groups = bundle.categoryGroups,
            isMultiCategory = isMultiCategory,
            usePairedRows = usePairedRows,
            strings = strings,
            superCategory = superCategory,
            allCategories = uiState.allCategories,
        )
    }

    val hasAnyPlayableAudio = remember(bundle) {
        bundle.categoryGroups.any { g ->
            g.adhkar.any { !it.audioFile.isNullOrBlank() || !it.audioUrl.isNullOrBlank() }
        }
    }
    val playAllState = remember(uiState.session, superCategory.id) {
        store.playAllButtonState(superCategory.id)
    }
    val session = uiState.session
    val activeDhikrId = if (session != null && session.listId == superCategory.id) {
        session.items.getOrNull(session.index.toInt())?.dhikrId
    } else {
        null
    }
    val activeIsPlaying = session != null &&
        session.listId == superCategory.id &&
        session.status == FfiAdhkarPlaybackStatus.PLAYING

    val activeRowIndex = remember(rows, activeDhikrId) {
        if (activeDhikrId == null) {
            null
        } else {
            detailRowIndexOf(rows, activeDhikrId)
        }
    }

    // Only the first composition uses the link's dhikr: a saved scroll position wins on return.
    val listState = rememberLazyListState(
        initialFirstVisibleItemIndex = remember(rows, focusDhikrId) {
            focusDhikrId?.let { detailRowIndexOf(rows, it) } ?: 0
        },
    )
    val jumpDirection by remember(activeRowIndex) {
        derivedStateOf {
            val target = activeRowIndex ?: return@derivedStateOf null
            val visibleIndices = listState.layoutInfo.visibleItemsInfo.map { it.index }
            if (visibleIndices.isEmpty() || target in visibleIndices) {
                null
            } else if (target < visibleIndices.first()) {
                JumpDirection.UP
            } else {
                JumpDirection.DOWN
            }
        }
    }

    val currentSubtitle by remember(rows, isMultiCategory, strings, superCategory, uiState.allCategories) {
        derivedStateOf {
            if (!isMultiCategory) return@derivedStateOf null
            val firstIdx = listState.firstVisibleItemIndex.coerceIn(0, (rows.size - 1).coerceAtLeast(0))
            when (val row = rows.getOrNull(firstIdx)) {
                is DetailListRow.Header -> row.shortTitle
                is DetailListRow.SingleCard -> row.sectionTitle
                is DetailListRow.PairedCards -> row.sectionTitle
                null -> bundle.categoryGroups.firstOrNull()?.let { group ->
                    localizedAdhkarCategoryShortTitle(
                        rawTitle = group.categoryTitle,
                        shortTitle = group.shortTitle,
                        strings = strings,
                        categoryId = group.categoryId,
                        superCategory = superCategory,
                        allCategories = uiState.allCategories,
                    )
                }
            }
        }
    }

    val shareA11y = bayaanString("common:actions.share")
    val artistLabel = strings.termAdhkar

    CompositionLocalProvider(LocalAdhkarQuranPassagesCache provides store.quranPassagesCache) {
    Column(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .testTag("adhkar_category_detail_${superCategory.id}"),
    ) {
        AdhkarTopBar(
            title = title,
            subtitle = currentSubtitle,
            onBack = onBack,
            centerTitle = true,
            trailing = {
                IconButton(
                    onClick = {
                        val url = store.backend.shareAdhkarUrl(superCategory.id)
                        val shareMsg = strings.format(
                            "home:adhkar.shareCategory",
                            mapOf("title" to title, "appName" to "Bayaan"),
                        ) + "\n$url"
                        launchAndroidShare(context, shareMsg)
                    },
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.Share,
                        contentDescription = shareA11y,
                        tint = colors.text,
                        modifier = Modifier.size(20.dp),
                    )
                }
                if (hasAnyPlayableAudio) {
                    AdhkarPlayAllButton(
                        state = playAllState,
                        onClick = {
                            val wasIdle = playAllState == FfiPlayAllButtonState.IDLE
                            val firstPlayableId = if (wasIdle) {
                                bundle.categoryGroups
                                    .asSequence()
                                    .flatMap { it.adhkar.asSequence() }
                                    .firstOrNull { !it.audioFile.isNullOrBlank() || !it.audioUrl.isNullOrBlank() }
                                    ?.id
                            } else {
                                null
                            }
                            store.pressPlayAll(
                                listId = superCategory.id,
                                isSaved = false,
                                artistLabel = artistLabel,
                                localizedListTitle = title,
                            )
                            if (firstPlayableId != null) {
                                onOpenDhikr(firstPlayableId)
                            }
                        },
                        modifier = Modifier.padding(end = 4.dp),
                    )
                }
            },
        )

        Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
            LazyColumn(
                state = listState,
                modifier = Modifier
                    .fillMaxSize()
                    .testTag("adhkar_detail_list"),
                contentPadding = PaddingValues(top = 4.dp, bottom = 36.dp + bottomChrome),
            ) {
                items(items = rows, key = { it.key }) { row ->
                    Box(
                        modifier = Modifier.fillMaxWidth(),
                        contentAlignment = Alignment.TopCenter,
                    ) {
                        val contentModifier = if (usePairedRows) {
                            Modifier.fillMaxWidth()
                        } else {
                            Modifier
                                .widthIn(max = 720.dp)
                                .fillMaxWidth()
                        }
                        when (row) {
                            is DetailListRow.Header -> {
                                AdhkarCategorySectionHeader(
                                    title = row.shortTitle,
                                    modifier = contentModifier.padding(
                                        horizontal = if (usePairedRows) horizontalPad - 16.dp else 0.dp,
                                    ),
                                )
                            }
                            is DetailListRow.SingleCard -> {
                                DhikrListItemCard(
                                    dhikr = row.dhikr,
                                    index = row.globalIndex,
                                    backend = store.backend,
                                    assetsRootDir = assetsRootDir,
                                    isCurrent = row.dhikr.id == activeDhikrId,
                                    isPlaying = activeIsPlaying && row.dhikr.id == activeDhikrId,
                                    showTranslation = uiState.layoutSettings.showTranslation,
                                    onClick = { onOpenDhikr(row.dhikr.id) },
                                    modifier = contentModifier
                                        .padding(horizontal = horizontalPad)
                                        .padding(bottom = rowGap),
                                )
                            }
                            is DetailListRow.PairedCards -> {
                                Row(
                                    modifier = contentModifier
                                        .height(IntrinsicSize.Max)
                                        .padding(horizontal = horizontalPad)
                                        .padding(bottom = rowGap),
                                    horizontalArrangement = Arrangement.spacedBy(rowGap),
                                ) {
                                    DhikrListItemCard(
                                        dhikr = row.left,
                                        index = row.leftIndex,
                                        backend = store.backend,
                                        assetsRootDir = assetsRootDir,
                                        isCurrent = row.left.id == activeDhikrId,
                                        isPlaying = activeIsPlaying && row.left.id == activeDhikrId,
                                        showTranslation = uiState.layoutSettings.showTranslation,
                                        onClick = { onOpenDhikr(row.left.id) },
                                        modifier = Modifier
                                            .weight(1f)
                                            .fillMaxHeight(),
                                    )
                                    if (row.right != null && row.rightIndex != null) {
                                        DhikrListItemCard(
                                            dhikr = row.right,
                                            index = row.rightIndex,
                                            backend = store.backend,
                                            assetsRootDir = assetsRootDir,
                                            isCurrent = row.right.id == activeDhikrId,
                                            isPlaying = activeIsPlaying && row.right.id == activeDhikrId,
                                            showTranslation = uiState.layoutSettings.showTranslation,
                                            onClick = { onOpenDhikr(row.right.id) },
                                            modifier = Modifier
                                                .weight(1f)
                                                .fillMaxHeight(),
                                        )
                                    } else {
                                        Spacer(modifier = Modifier.weight(1f))
                                    }
                                }
                            }
                        }
                    }
                }
            }

            AdhkarJumpPill(
                direction = jumpDirection,
                playing = activeIsPlaying,
                onClick = {
                    activeRowIndex?.let { target ->
                        scope.launch { listState.animateScrollToItem(target) }
                    }
                },
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .padding(top = 10.dp),
            )
        }
    }
    }
}

/** Index of the row that holds [dhikrId] (single card or either half of a pair), or null. */
private fun detailRowIndexOf(rows: List<DetailListRow>, dhikrId: String): Int? =
    rows.indexOfFirst { row ->
        when (row) {
            is DetailListRow.SingleCard -> row.dhikr.id == dhikrId
            is DetailListRow.PairedCards -> row.left.id == dhikrId || row.right?.id == dhikrId
            is DetailListRow.Header -> false
        }
    }.takeIf { it >= 0 }

private fun buildCategoryDetailRows(
    groups: List<FfiAdhkarCategoryGroup>,
    isMultiCategory: Boolean,
    usePairedRows: Boolean,
    strings: BayaanStrings,
    superCategory: FfiAdhkarSuperCategory,
    allCategories: Collection<FfiAdhkarSuperCategory>,
): List<DetailListRow> {
    val result = mutableListOf<DetailListRow>()
    var globalIndex = 0
    for (group in groups) {
        val localizedShort = localizedAdhkarCategoryShortTitle(
            rawTitle = group.categoryTitle,
            shortTitle = group.shortTitle,
            strings = strings,
            categoryId = group.categoryId,
            superCategory = superCategory,
            allCategories = allCategories,
        )
        if (isMultiCategory) {
            result += DetailListRow.Header(
                key = "header_${group.categoryId}_${result.size}",
                shortTitle = localizedShort,
            )
        }
        if (usePairedRows) {
            var i = 0
            while (i < group.adhkar.size) {
                val left = group.adhkar[i]
                val leftIdx = globalIndex++
                val right = group.adhkar.getOrNull(i + 1)
                val rightIdx = if (right != null) globalIndex++ else null
                result += DetailListRow.PairedCards(
                    key = "pair_${group.categoryId}_${left.id}",
                    left = left,
                    leftIndex = leftIdx,
                    right = right,
                    rightIndex = rightIdx,
                    sectionTitle = localizedShort,
                )
                i += 2
            }
        } else {
            for (dhikr in group.adhkar) {
                val idx = globalIndex++
                result += DetailListRow.SingleCard(
                    key = "card_${group.categoryId}_${dhikr.id}_$idx",
                    dhikr = dhikr,
                    globalIndex = idx,
                    sectionTitle = localizedShort,
                )
            }
        }
    }
    return result
}

// ── 3. Saved Adhkar Screen (`app/(tabs)/(a.home)/adhkar/saved/index.tsx`) ─────

@Composable
fun SavedAdhkarScreen(
    savedItems: List<FfiDhikrEntry>,
    uiState: AdhkarUiState,
    store: AdhkarStore,
    assetsRootDir: File?,
    onBack: () -> Unit,
    onOpenDhikr: (dhikrId: String) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val config = LocalConfiguration.current
    val scope = rememberCoroutineScope()

    val bottomChrome = LocalFloatingChromeBottomPadding.current
    val savedTitle = bayaanString("home:adhkar.saved")
    val emptyTitle = bayaanString("home:adhkar.noSavedYet")
    val emptyHint = bayaanString("home:adhkar.noSavedHint")
    val usePairedRows = config.screenWidthDp >= DHIKR_PAIRS_MIN_WIDTH_DP
    val horizontalPad = if (usePairedRows) 32.dp else 16.dp
    val rowGap = 20.dp

    val hasAnyPlayable = remember(savedItems) {
        savedItems.any { !it.audioFile.isNullOrBlank() || !it.audioUrl.isNullOrBlank() }
    }
    val playAllState = remember(uiState.session) {
        store.playAllButtonState(SAVED_ADHKAR_LIST_ID)
    }
    val session = uiState.session
    val activeDhikrId = if (session != null && session.listId == SAVED_ADHKAR_LIST_ID) {
        session.items.getOrNull(session.index.toInt())?.dhikrId
    } else {
        null
    }
    val activeIsPlaying = session != null &&
        session.listId == SAVED_ADHKAR_LIST_ID &&
        session.status == FfiAdhkarPlaybackStatus.PLAYING

    val rows = remember(savedItems, usePairedRows) {
        if (usePairedRows) {
            savedItems.chunked(2).mapIndexed { chunkIdx, chunk ->
                DetailListRow.PairedCards(
                    key = "saved_pair_${chunk[0].id}",
                    left = chunk[0],
                    leftIndex = chunkIdx * 2,
                    right = chunk.getOrNull(1),
                    rightIndex = if (chunk.size > 1) chunkIdx * 2 + 1 else null,
                    sectionTitle = savedTitle,
                )
            }
        } else {
            savedItems.mapIndexed { idx, dhikr ->
                DetailListRow.SingleCard(
                    key = "saved_card_${dhikr.id}",
                    dhikr = dhikr,
                    globalIndex = idx,
                    sectionTitle = savedTitle,
                )
            }
        }
    }

    val activeRowIndex = remember(rows, activeDhikrId) {
        if (activeDhikrId == null) {
            null
        } else {
            detailRowIndexOf(rows, activeDhikrId)
        }
    }

    val listState = rememberLazyListState()
    val jumpDirection by remember(activeRowIndex) {
        derivedStateOf {
            val target = activeRowIndex ?: return@derivedStateOf null
            val visibleIndices = listState.layoutInfo.visibleItemsInfo.map { it.index }
            if (visibleIndices.isEmpty() || target in visibleIndices) {
                null
            } else if (target < visibleIndices.first()) {
                JumpDirection.UP
            } else {
                JumpDirection.DOWN
            }
        }
    }

    CompositionLocalProvider(LocalAdhkarQuranPassagesCache provides store.quranPassagesCache) {
    Column(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .testTag("saved_adhkar_screen"),
    ) {
        val savedSubtitle = if (savedItems.isNotEmpty()) {
            bayaanPlural(
                key = "home:adhkar.count",
                count = savedItems.size.toLong(),
                params = mapOf("count" to bayaanNumber(savedItems.size)),
            )
        } else {
            null
        }
        AdhkarTopBar(
            title = savedTitle,
            subtitle = savedSubtitle,
            onBack = onBack,
            centerTitle = true,
            trailing = {
                if (savedItems.isNotEmpty() && hasAnyPlayable) {
                    AdhkarPlayAllButton(
                        state = playAllState,
                        onClick = {
                            val wasIdle = playAllState == FfiPlayAllButtonState.IDLE
                            val firstPlayableId = if (wasIdle) {
                                savedItems
                                    .firstOrNull { !it.audioFile.isNullOrBlank() || !it.audioUrl.isNullOrBlank() }
                                    ?.id
                            } else {
                                null
                            }
                            store.pressPlayAll(
                                listId = SAVED_ADHKAR_LIST_ID,
                                isSaved = true,
                                artistLabel = strings.termAdhkar,
                                localizedListTitle = savedTitle,
                            )
                            if (firstPlayableId != null) {
                                onOpenDhikr(firstPlayableId)
                            }
                        },
                        modifier = Modifier.padding(end = 4.dp),
                    )
                }
            },
        )

        if (savedItems.isEmpty()) {
            Column(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .padding(horizontal = 32.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                Box(
                    modifier = Modifier
                        .size(64.dp)
                        .clip(CircleShape)
                        .background(colors.text(0.06f)),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.Rounded.BookmarkBorder,
                        contentDescription = null,
                        tint = colors.textSecondary,
                        modifier = Modifier.size(30.dp),
                    )
                }
                Spacer(modifier = Modifier.height(16.dp))
                Text(
                    text = emptyTitle,
                    style = Bayaan.type.style(size = 18f, weight = FontWeight.SemiBold),
                    color = colors.text,
                    textAlign = TextAlign.Center,
                )
                Spacer(modifier = Modifier.height(8.dp))
                Text(
                    text = emptyHint,
                    style = Bayaan.type.style(size = 14f, weight = FontWeight.Normal, lineHeight = 20f),
                    color = colors.textSecondary,
                    textAlign = TextAlign.Center,
                )
            }
        } else {
            Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
                LazyColumn(
                    state = listState,
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(top = 8.dp, bottom = 36.dp + bottomChrome),
                ) {
                    items(items = rows, key = { it.key }) { row ->
                        Box(
                            modifier = Modifier.fillMaxWidth(),
                            contentAlignment = Alignment.TopCenter,
                        ) {
                            when (row) {
                                is DetailListRow.SingleCard -> {
                                    DhikrListItemCard(
                                        dhikr = row.dhikr,
                                        index = row.globalIndex,
                                        backend = store.backend,
                                        assetsRootDir = assetsRootDir,
                                        isCurrent = row.dhikr.id == activeDhikrId,
                                        isPlaying = activeIsPlaying && row.dhikr.id == activeDhikrId,
                                        showTranslation = uiState.layoutSettings.showTranslation,
                                        onClick = { onOpenDhikr(row.dhikr.id) },
                                        modifier = Modifier
                                            .widthIn(max = 720.dp)
                                            .fillMaxWidth()
                                            .padding(horizontal = horizontalPad)
                                            .padding(bottom = rowGap),
                                    )
                                }
                                is DetailListRow.PairedCards -> {
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .height(IntrinsicSize.Max)
                                            .padding(horizontal = horizontalPad)
                                            .padding(bottom = rowGap),
                                        horizontalArrangement = Arrangement.spacedBy(rowGap),
                                    ) {
                                        DhikrListItemCard(
                                            dhikr = row.left,
                                            index = row.leftIndex,
                                            backend = store.backend,
                                            assetsRootDir = assetsRootDir,
                                            isCurrent = row.left.id == activeDhikrId,
                                            isPlaying = activeIsPlaying && row.left.id == activeDhikrId,
                                            showTranslation = uiState.layoutSettings.showTranslation,
                                            onClick = { onOpenDhikr(row.left.id) },
                                            modifier = Modifier
                                                .weight(1f)
                                                .fillMaxHeight(),
                                        )
                                        if (row.right != null && row.rightIndex != null) {
                                            DhikrListItemCard(
                                                dhikr = row.right,
                                                index = row.rightIndex,
                                                backend = store.backend,
                                                assetsRootDir = assetsRootDir,
                                                isCurrent = row.right.id == activeDhikrId,
                                                isPlaying = activeIsPlaying && row.right.id == activeDhikrId,
                                                showTranslation = uiState.layoutSettings.showTranslation,
                                                onClick = { onOpenDhikr(row.right.id) },
                                                modifier = Modifier
                                                    .weight(1f)
                                                    .fillMaxHeight(),
                                            )
                                        } else {
                                            Spacer(modifier = Modifier.weight(1f))
                                        }
                                    }
                                }
                                is DetailListRow.Header -> Unit
                            }
                        }
                    }
                }

                AdhkarJumpPill(
                    direction = jumpDirection,
                    playing = activeIsPlaying,
                    onClick = {
                        activeRowIndex?.let { target ->
                            scope.launch { listState.animateScrollToItem(target) }
                        }
                    },
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .padding(top = 10.dp),
                )
            }
        }
    }
    }
}

// ── 4. Horizontal Pager Dhikr Reader (`DhikrReader.tsx` & `[dhikrId].tsx`) ────

@Composable
fun DhikrReaderScreen(
    items: List<FfiDhikrEntry>,
    initialDhikrId: String?,
    superCategory: FfiAdhkarSuperCategory?,
    listId: String,
    isSavedList: Boolean,
    uiState: AdhkarUiState,
    playerState: PlayerUiState,
    store: AdhkarStore,
    assetsRootDir: File?,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    initialShowTasbeeh: Boolean = false,
) {
    val colors = Bayaan.colors
    val context = LocalContext.current
    val haptic = LocalHapticFeedback.current
    val strings = LocalBayaanStrings.current

    if (items.isEmpty()) {
        Column(
            modifier = modifier
                .fillMaxSize()
                .background(colors.background),
        ) {
            AdhkarTopBar(title = bayaanString("home:adhkar.dhikr"), onBack = onBack)
            Box(modifier = Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                Text(
                    text = bayaanString("home:adhkar.noneFound"),
                    style = Bayaan.type.body,
                    color = colors.textSecondary,
                )
            }
        }
        return
    }

    val normalizedInitialId = remember(initialDhikrId) { stripAdhkarTrackPrefix(initialDhikrId) }
    val initialIndex = remember(items, normalizedInitialId) {
        if (normalizedInitialId == null) {
            0
        } else {
            items.indexOfFirst { it.id == normalizedInitialId }.coerceAtLeast(0)
        }
    }
    val pagerState = rememberPagerState(initialPage = initialIndex, pageCount = { items.size })

    val localizedListTitle = remember(listId, superCategory, isSavedList, strings.isRtl) {
        if (isSavedList) {
            strings.get("home:adhkar.saved")
        } else if (superCategory != null) {
            if (strings.isRtl && superCategory.arabicTitle.isNotBlank()) {
                superCategory.arabicTitle
            } else {
                superCategory.title
            }
        } else {
            localizedAdhkarListTitle(
                listId = listId,
                fallbackTitle = listId,
                categories = uiState.allCategories,
                isRtl = strings.isRtl,
                savedLabel = strings.get("home:adhkar.saved"),
            )
        }
    }

    val activeSessionDhikrId = uiState.session
        ?.takeIf { it.listId == listId && it.mode == FfiAdhkarPlaybackMode.ALL }
        ?.let { it.items.getOrNull(it.index.toInt())?.dhikrId }

    var pendingProgrammaticPage by remember(listId) { mutableStateOf<Int?>(null) }
    var lastFollowedDhikrId by rememberSaveable(listId) { mutableStateOf(activeSessionDhikrId) }

    // Report strictly manual user swipes to Rust session reducer (skip initial mount & programmatic auto-scrolls)
    LaunchedEffect(pagerState, listId, items) {
        var hasObservedInitial = false
        snapshotFlow { pagerState.settledPage }
            .distinctUntilChanged()
            .collect { page ->
                if (!hasObservedInitial) {
                    hasObservedInitial = true
                    return@collect
                }
                if (pendingProgrammaticPage == page) {
                    pendingProgrammaticPage = null
                    return@collect
                }
                pendingProgrammaticPage = null
                items.getOrNull(page)?.let { current ->
                    store.onSwipedTo(
                        listId = listId,
                        dhikrId = current.id,
                        artistLabel = strings.termAdhkar,
                        localizedListTitle = localizedListTitle,
                    )
                }
            }
    }

    // Follow Play-All auto-advances in the pager ONLY when the active Play-All dhikr actually changes
    LaunchedEffect(activeSessionDhikrId, items) {
        if (activeSessionDhikrId != null && activeSessionDhikrId != lastFollowedDhikrId) {
            lastFollowedDhikrId = activeSessionDhikrId
            val targetIdx = items.indexOfFirst { it.id == activeSessionDhikrId }
            if (targetIdx >= 0 && targetIdx != pagerState.currentPage) {
                pendingProgrammaticPage = targetIdx
                pagerState.animateScrollToPage(targetIdx)
            }
        } else if (activeSessionDhikrId == null) {
            lastFollowedDhikrId = null
        }
    }

    var showLayoutSheet by remember { mutableStateOf(false) }
    var copySheetDhikr by remember { mutableStateOf<FfiDhikrEntry?>(null) }

    val currentDhikr = items[pagerState.currentPage.coerceIn(0, items.lastIndex)]
    val headerTitle = remember(
        currentDhikr.categoryId,
        currentDhikr.categoryName,
        isSavedList,
        strings,
        superCategory,
        uiState.allCategories,
    ) {
        if (isSavedList) {
            strings.get("home:adhkar.saved")
        } else {
            val englishShort = runCatching { store.backend.shortenCategoryTitle(currentDhikr.categoryName) }
                .getOrDefault(currentDhikr.categoryName)
            localizedAdhkarCategoryShortTitle(
                rawTitle = currentDhikr.categoryName,
                shortTitle = englishShort,
                strings = strings,
                categoryId = currentDhikr.categoryId,
                superCategory = superCategory,
                allCategories = uiState.allCategories,
            )
        }
    }
    val positionSubtitle = bayaanString(
        "home:adhkar.position",
        mapOf(
            "current" to bayaanNumber(pagerState.currentPage + 1),
            "total" to bayaanNumber(items.size),
        ),
    )
    val shareA11y = bayaanString("common:actions.share")

    CompositionLocalProvider(LocalAdhkarQuranPassagesCache provides store.quranPassagesCache) {
    Column(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .testTag("dhikr_reader_screen"),
    ) {
        AdhkarTopBar(
            title = headerTitle,
            subtitle = positionSubtitle,
            onBack = onBack,
            centerTitle = true,
            trailing = if (!isSavedList && superCategory != null) {
                {
                    IconButton(
                        onClick = {
                            val url = store.backend.shareDhikrUrl(superCategory.id, currentDhikr.id)
                            val msg = strings.format(
                                "home:adhkar.shareDhikr",
                                mapOf("appName" to "Bayaan"),
                            ) + "\n$url"
                            launchAndroidShare(context, msg)
                        },
                    ) {
                        BayaanIconImage(
                            icon = BayaanIcon.Share,
                            contentDescription = shareA11y,
                            tint = colors.text,
                            modifier = Modifier.size(20.dp),
                        )
                    }
                }
            } else {
                null
            },
        )

        HorizontalPager(
            state = pagerState,
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth(),
        ) { page ->
            val dhikr = items[page]
            val countKey = remember(dhikr.id, superCategory?.id) {
                store.countKeyFor(dhikr.id, superCategory?.id)
            }
            val currentCount = uiState.countsByKey[countKey] ?: 0
            val isSaved = dhikr.id in uiState.favoriteIds

            DhikrReaderPage(
                dhikr = dhikr,
                listId = listId,
                superCategory = superCategory,
                layoutSettings = uiState.layoutSettings,
                session = uiState.session,
                playerState = playerState,
                repeatSingle = uiState.isRepeatActive(listId, dhikr.id),
                count = currentCount,
                isSaved = isSaved,
                backend = store.backend,
                assetsRootDir = assetsRootDir,
                initialShowTasbeeh = initialShowTasbeeh,
                onIncrementTasbeeh = {
                    store.incrementTasbeeh(
                        dhikrId = dhikr.id,
                        superCategoryId = superCategory?.id,
                        targetCount = dhikr.repeatCount.toInt().coerceAtLeast(1),
                    )
                },
                onResetTasbeeh = {
                    store.resetTasbeeh(dhikrId = dhikr.id, superCategoryId = superCategory?.id)
                },
                onPlayPause = {
                    store.pressCard(
                        listId = listId,
                        dhikrId = dhikr.id,
                        isSaved = isSavedList,
                        artistLabel = strings.termAdhkar,
                        localizedListTitle = localizedListTitle,
                        fallbackDhikr = dhikr,
                    )
                },
                onToggleRepeat = { store.toggleRepeat(listId, dhikr.id) },
                onSeekMs = { store.seekToMs(it) },
                onCopy = { copySheetDhikr = dhikr },
                onToggleBookmark = {
                    store.toggleFavorite(dhikr.id)
                    AdhkarHaptics.lightTap(context, haptic)
                },
                onShareText = {
                    val text = buildDhikrShareText(
                        dhikr = dhikr,
                        backend = store.backend,
                        settings = uiState.layoutSettings,
                    )
                    launchAndroidShare(context, text)
                },
                onOpenLayout = { showLayoutSheet = true },
            )
        }
    }
    }

    if (showLayoutSheet) {
        AdhkarLayoutSheet(
            settings = uiState.layoutSettings,
            assetsRootDir = assetsRootDir,
            onSettingsChange = { transform -> store.updateLayoutSettings(transform) },
            onDismiss = { showLayoutSheet = false },
        )
    }

    copySheetDhikr?.let { target ->
        AdhkarCopyOptionsSheet(
            dhikr = target,
            backend = store.backend,
            onDismiss = { copySheetDhikr = null },
        )
    }
}

@Composable
fun DhikrReaderPage(
    dhikr: FfiDhikrEntry,
    listId: String,
    superCategory: FfiAdhkarSuperCategory?,
    layoutSettings: AdhkarLayoutSettings,
    session: FfiAdhkarPlaybackSession?,
    playerState: PlayerUiState,
    repeatSingle: Boolean,
    count: Int,
    isSaved: Boolean,
    backend: AdhkarBackend,
    assetsRootDir: File?,
    onIncrementTasbeeh: () -> Int,
    onResetTasbeeh: () -> Unit,
    onPlayPause: () -> Unit,
    onToggleRepeat: () -> Unit,
    onSeekMs: (Long) -> Unit,
    onCopy: () -> Unit,
    onToggleBookmark: () -> Unit,
    onShareText: () -> Unit,
    onOpenLayout: () -> Unit,
    modifier: Modifier = Modifier,
    initialShowTasbeeh: Boolean = false,
) {
    val colors = Bayaan.colors
    val repeatCount = dhikr.repeatCount.toInt().coerceAtLeast(1)
    var showTasbeeh by rememberSaveable(dhikr.id, initialShowTasbeeh) {
        mutableStateOf(initialShowTasbeeh)
    }
    var showInstruction by rememberSaveable(dhikr.id) { mutableStateOf(false) }

    val instructionText = dhikr.reference.trim().takeIf { it.isNotEmpty() }
    val showInfoLabel = bayaanString("player:adhkar.showInfo")
    val hideInfoLabel = bayaanString("player:adhkar.hideInfo")
    val showInfoA11y = bayaanString("player:adhkar.a11y.showInstruction")
    val hideInfoA11y = bayaanString("player:adhkar.a11y.hideInstruction")

    Box(
        modifier = modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState()),
        contentAlignment = Alignment.TopCenter,
    ) {
        Column(
            modifier = Modifier
                .widthIn(max = 720.dp)
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            // 1. Repeat Count pill badge (shown when repeatCount > 1; tap toggles concentric TasbeehCounter)
            if (repeatCount > 1) {
                val reciteLabel = bayaanPlural(
                    key = "player:adhkar.reciteTimes",
                    count = repeatCount.toLong(),
                    params = mapOf("count" to bayaanNumber(repeatCount)),
                )
                Surface(
                    shape = RoundedCornerShape(20.dp),
                    color = colors.textSecondary(0.10f),
                    border = BorderStroke(1.dp, colors.border.copy(alpha = 0.15f)),
                    modifier = Modifier
                        .padding(bottom = 16.dp)
                        .testTag("dhikr_reader_repeat_badge"),
                ) {
                    Text(
                        text = reciteLabel,
                        style = Bayaan.type.style(size = 14f, weight = FontWeight.SemiBold),
                        color = colors.textSecondary,
                        modifier = Modifier
                            .clickable { showTasbeeh = !showTasbeeh }
                            .padding(horizontal = 16.dp, vertical = 8.dp),
                    )
                }

                AnimatedVisibility(
                    visible = showTasbeeh,
                    enter = fadeIn() + expandVertically(),
                    exit = fadeOut() + shrinkVertically(),
                ) {
                    TasbeehCounter(
                        count = count,
                        targetCount = repeatCount,
                        onIncrement = onIncrementTasbeeh,
                        onReset = onResetTasbeeh,
                        modifier = Modifier.padding(bottom = 12.dp),
                    )
                }
            } else if (showTasbeeh) {
                TasbeehCounter(
                    count = count,
                    targetCount = repeatCount,
                    onIncrement = onIncrementTasbeeh,
                    onReset = onResetTasbeeh,
                    modifier = Modifier.padding(bottom = 12.dp),
                )
            }

            // 2. Arabic Text (ScheherazadeNew + Hafs Digital Khatt Quran spans, physically right-aligned)
            if (dhikr.arabic.isNotBlank()) {
                AdhkarArabicText(
                    dhikrId = dhikr.id,
                    arabic = dhikr.arabic,
                    fontSizeSp = layoutSettings.arabicFontSizeSp,
                    backend = backend,
                    assetsRootDir = assetsRootDir,
                    textAlign = TextAlign.Right,
                    lineHeightMultiplier = 1.8f,
                    modifier = Modifier
                        .padding(horizontal = 8.dp)
                        .padding(bottom = 16.dp),
                )
            }

            // 3. Inline Audio Controls + Action Row
            AdhkarAudioControls(
                dhikr = dhikr,
                listId = listId,
                session = session,
                playerState = playerState,
                repeatSingle = repeatSingle,
                isBookmarked = isSaved,
                onPlayPause = onPlayPause,
                onToggleRepeat = onToggleRepeat,
                onSeekMs = onSeekMs,
                onCopy = onCopy,
                onToggleBookmark = onToggleBookmark,
                onShare = onShareText,
                onOpenLayout = onOpenLayout,
                modifier = Modifier.padding(top = 4.dp, bottom = 8.dp),
            )

            // 4. Translation
            if (layoutSettings.showTranslation && dhikr.translation.isNotBlank()) {
                HorizontalDivider(
                    color = colors.border.copy(alpha = 0.30f),
                    modifier = Modifier.padding(vertical = 20.dp),
                )
                AdhkarLatinText(
                    text = dhikr.translation,
                    variant = AdhkarLatinVariant.TRANSLATION,
                    fontSizeSp = layoutSettings.translationFontSizeSp,
                    color = colors.textSecondary,
                    backend = backend,
                    modifier = Modifier.padding(bottom = 8.dp),
                )
            }

            // 5. Transliteration
            if (layoutSettings.showTransliteration && dhikr.transliteration.isNotBlank()) {
                HorizontalDivider(
                    color = colors.border.copy(alpha = 0.30f),
                    modifier = Modifier.padding(vertical = 20.dp),
                )
                AdhkarLatinText(
                    text = dhikr.transliteration,
                    variant = AdhkarLatinVariant.TRANSLITERATION,
                    fontSizeSp = layoutSettings.transliterationFontSizeSp,
                    color = colors.textSecondary(0.70f),
                    backend = backend,
                    modifier = Modifier.padding(bottom = 8.dp),
                )
            }

            // 6. Collapsible Instruction / Reference Accordion
            if (instructionText != null) {
                Spacer(modifier = Modifier.height(16.dp))
                Surface(
                    modifier = Modifier
                        .fillMaxWidth()
                        .testTag("dhikr_instruction_toggle"),
                    shape = RoundedCornerShape(12.dp),
                    color = colors.textSecondary(0.08f),
                    border = BorderStroke(1.dp, colors.border.copy(alpha = 0.15f)),
                ) {
                    Column(modifier = Modifier.fillMaxWidth()) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .semantics {
                                    role = Role.Button
                                    contentDescription = if (showInstruction) hideInfoA11y else showInfoA11y
                                }
                                .clickable { showInstruction = !showInstruction }
                                .padding(horizontal = 14.dp, vertical = 12.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Icon(
                                    imageVector = Icons.Outlined.Info,
                                    contentDescription = null,
                                    tint = colors.textSecondary,
                                    modifier = Modifier.size(16.dp),
                                )
                                Text(
                                    text = if (showInstruction) hideInfoLabel else showInfoLabel,
                                    style = Bayaan.type.style(size = 14f, weight = FontWeight.Medium),
                                    color = colors.textSecondary,
                                )
                            }
                            Icon(
                                imageVector = if (showInstruction) {
                                    Icons.Rounded.ExpandLess
                                } else {
                                    Icons.Rounded.ExpandMore
                                },
                                contentDescription = null,
                                tint = colors.textSecondary,
                                modifier = Modifier.size(18.dp),
                            )
                        }

                        AnimatedVisibility(
                            visible = showInstruction,
                            enter = fadeIn() + expandVertically(),
                            exit = fadeOut() + shrinkVertically(),
                        ) {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 14.dp)
                                    .padding(bottom = 14.dp),
                            ) {
                                HorizontalDivider(
                                    color = colors.border.copy(alpha = 0.15f),
                                    modifier = Modifier.padding(bottom = 10.dp),
                                )
                                Text(
                                    text = instructionText,
                                    style = Bayaan.type.style(size = 13f, weight = FontWeight.Normal, lineHeight = 20f)
                                        .withContentDirection(TextAlign.Start, LocalLayoutDirection.current),
                                    color = colors.textSecondary,
                                    modifier = Modifier.fillMaxWidth(),
                                )
                            }
                        }
                    }
                }
            }

            Spacer(modifier = Modifier.height(40.dp + LocalFloatingChromeBottomPadding.current))
        }
    }
}

internal fun buildDhikrShareText(
    dhikr: FfiDhikrEntry,
    backend: AdhkarBackend,
    settings: AdhkarLayoutSettings,
): String {
    val parts = mutableListOf<String>()
    if (dhikr.arabic.isNotBlank()) {
        parts += runCatching { backend.copyText(dhikr.arabic) }.getOrDefault(dhikr.arabic)
    }
    if (settings.showTranslation && dhikr.translation.isNotBlank()) {
        parts += runCatching { backend.translationCopyText(dhikr.translation) }
            .getOrDefault(dhikr.translation)
    }
    if (settings.showTransliteration && dhikr.transliteration.isNotBlank()) {
        parts += runCatching { backend.copyText(dhikr.transliteration) }
            .getOrDefault(dhikr.transliteration)
    }
    if (dhikr.reference.isNotBlank()) {
        parts += dhikr.reference.trim()
    }
    return parts.joinToString("\n\n")
}

private fun launchAndroidShare(context: Context, text: String) {
    if (text.isBlank()) return
    val sendIntent = Intent(Intent.ACTION_SEND).apply {
        type = "text/plain"
        putExtra(Intent.EXTRA_TEXT, text)
    }
    val chooser = Intent.createChooser(sendIntent, null).apply {
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    runCatching { context.startActivity(chooser) }
}
