package com.bayaan.nativeapp.ui.collection

import android.util.Log
import android.widget.Toast
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob

/**
 * Scope for Collection writes. A failed one is logged and reported in a toast instead of closing the app.
 * The [SupervisorJob] keeps the failure away from the composition's own job, which it would cancel.
 */
@Composable
internal fun rememberCollectionScope(): CoroutineScope {
    val context = LocalContext.current.applicationContext
    val message by rememberUpdatedState(
        LocalBayaanStrings.current.get("common:status.error", "Something went wrong"),
    )
    val compositionScope = rememberCoroutineScope()
    return remember(compositionScope, context) {
        val handler = CoroutineExceptionHandler { _, error ->
            Log.w("CollectionScreen", "Collection action failed", error)
            ContextCompat.getMainExecutor(context).execute {
                Toast.makeText(context, message, Toast.LENGTH_SHORT).show()
            }
        }
        val parent = compositionScope.coroutineContext
        CoroutineScope(parent + SupervisorJob(parent[Job]) + handler)
    }
}
