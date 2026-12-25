package com.bayaan.nativeapp.ui.home

import android.content.Context
import android.content.Intent
import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiHomeCardAction
import com.bayaan.core.ffi.FfiHomeCardActionId
import com.bayaan.core.ffi.FfiHomeCardOptionsInput
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon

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
