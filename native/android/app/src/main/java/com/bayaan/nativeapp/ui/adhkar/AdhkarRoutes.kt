package com.bayaan.nativeapp.ui.adhkar

import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.listSaver

/** One level of the in-screen Adhkar stack (`app/(tabs)/(a.home)/adhkar/_layout.tsx`). */
internal sealed interface AdhkarRoute {
    data object Hub : AdhkarRoute

    /** [focusDhikrId] is the dhikr a `adhkar/<superId>?dhikr=<id>` link opens the list at. */
    data class CategoryDetail(val superId: String, val focusDhikrId: String? = null) : AdhkarRoute
    data object Saved : AdhkarRoute
    data class Reader(
        val listId: String,
        val superId: String?,
        val initialDhikrId: String?,
        val isSaved: Boolean,
    ) : AdhkarRoute
}

/** Key of the saved UI state (scroll position, pager page) of [route] at [depth] in the stack. */
internal fun adhkarRouteStateKey(depth: Int, route: AdhkarRoute): String = when (route) {
    AdhkarRoute.Hub -> "$depth:hub"
    is AdhkarRoute.CategoryDetail -> "$depth:cat:${route.superId}:${route.focusDhikrId.orEmpty()}"
    AdhkarRoute.Saved -> "$depth:saved"
    is AdhkarRoute.Reader -> "$depth:reader:${route.listId}:${route.initialDhikrId.orEmpty()}"
}

internal fun adhkarStackStateKeys(stack: List<AdhkarRoute>): List<String> =
    stack.mapIndexed(::adhkarRouteStateKey)

/** Whether the change from [previous] to [next] opens or closes a reader; each reader starts afresh. */
internal fun opensOrClosesAdhkarReader(previous: List<AdhkarRoute>, next: List<AdhkarRoute>): Boolean =
    previous != next && (previous.lastOrNull() is AdhkarRoute.Reader || next.lastOrNull() is AdhkarRoute.Reader)

/**
 * The levels above the hub that show [dhikrId] of [listId], as a person would open them by hand:
 * the list, then its reader (`openPlayingDhikr.ts:43-83`). Without a dhikr only the list opens.
 */
internal fun adhkarListRoutes(
    listId: String,
    dhikrId: String?,
    focusDhikrInList: Boolean = false,
): List<AdhkarRoute> {
    val isSaved = listId.equals(SAVED_ADHKAR_LIST_ID, ignoreCase = true)
    if (dhikrId == null || focusDhikrInList) {
        return listOf(if (isSaved) AdhkarRoute.Saved else AdhkarRoute.CategoryDetail(listId, dhikrId))
    }
    return listOf(
        if (isSaved) AdhkarRoute.Saved else AdhkarRoute.CategoryDetail(listId),
        AdhkarRoute.Reader(
            listId = if (isSaved) SAVED_ADHKAR_LIST_ID else listId,
            superId = if (isSaved) null else listId,
            initialDhikrId = dhikrId,
            isSaved = isSaved,
        ),
    )
}

private const val ROUTE_FIELD_COUNT = 5
private const val ROUTE_HUB = "hub"
private const val ROUTE_CATEGORY = "category"
private const val ROUTE_SAVED = "saved"
private const val ROUTE_READER = "reader"

/** Flattens the stack to [ROUTE_FIELD_COUNT] strings per route: type, listId, superId, dhikrId, isSaved. */
internal fun encodeAdhkarRouteStack(stack: List<AdhkarRoute>): List<String> = stack.flatMap { route ->
    when (route) {
        AdhkarRoute.Hub -> listOf(ROUTE_HUB, "", "", "", "")
        is AdhkarRoute.CategoryDetail ->
            listOf(ROUTE_CATEGORY, "", route.superId, route.focusDhikrId.orEmpty(), "")
        AdhkarRoute.Saved -> listOf(ROUTE_SAVED, "", "", "", "")
        is AdhkarRoute.Reader -> listOf(
            ROUTE_READER,
            route.listId,
            route.superId.orEmpty(),
            route.initialDhikrId.orEmpty(),
            route.isSaved.toString(),
        )
    }
}

/** Reverses [encodeAdhkarRouteStack]; malformed data opens the hub. */
internal fun decodeAdhkarRouteStack(fields: List<String>): List<AdhkarRoute> {
    val hubOnly = listOf(AdhkarRoute.Hub)
    if (fields.isEmpty() || fields.size % ROUTE_FIELD_COUNT != 0) return hubOnly
    val stack = fields.chunked(ROUTE_FIELD_COUNT).map { (type, listId, superId, dhikrId, isSaved) ->
        when (type) {
            ROUTE_HUB -> AdhkarRoute.Hub
            ROUTE_CATEGORY -> {
                if (superId.isEmpty()) return hubOnly
                AdhkarRoute.CategoryDetail(superId, dhikrId.ifEmpty { null })
            }
            ROUTE_SAVED -> AdhkarRoute.Saved
            ROUTE_READER -> {
                if (listId.isEmpty()) return hubOnly
                AdhkarRoute.Reader(
                    listId = listId,
                    superId = superId.ifEmpty { null },
                    initialDhikrId = dhikrId.ifEmpty { null },
                    isSaved = isSaved.toBooleanStrictOrNull() ?: return hubOnly,
                )
            }
            else -> return hubOnly
        }
    }
    return if (stack.first() == AdhkarRoute.Hub) stack else hubOnly
}

internal val AdhkarRouteStackSaver: Saver<List<AdhkarRoute>, Any> = listSaver(
    save = { encodeAdhkarRouteStack(it) },
    restore = { decodeAdhkarRouteStack(it) },
)
