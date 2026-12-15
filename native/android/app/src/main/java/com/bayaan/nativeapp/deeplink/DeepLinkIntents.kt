package com.bayaan.nativeapp.deeplink

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import com.bayaan.core.ffi.BayaanEngineInterface

/**
 * Thin Android wrapper that turns a Bayaan link into an [Intent] or [PendingIntent].
 * All canonical link URIs are produced strictly via [BayaanDeepLinkRouter.toUri] (backed by Rust
 * `BayaanEngine.buildDeepLinkUrl`), scoped strictly to `context.packageName`.
 */
object DeepLinkIntents {

    fun viewIntent(
        context: Context,
        destination: DeepLinkDestination,
        engine: BayaanEngineInterface? = null,
    ): Intent = viewIntent(context, BayaanDeepLinkRouter.toUri(destination, engine) ?: homeUri())

    fun viewIntent(context: Context, uri: String): Intent =
        Intent(Intent.ACTION_VIEW, Uri.parse(uri)).apply {
            setPackage(context.packageName)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }

    /**
     * A [PendingIntent] that opens [destination]. [requestCode] only needs to differ between
     * widgets/targets that would otherwise share one intent.
     */
    fun pendingIntent(
        context: Context,
        destination: DeepLinkDestination,
        requestCode: Int = 0,
        engine: BayaanEngineInterface? = null,
    ): PendingIntent = PendingIntent.getActivity(
        context,
        requestCode,
        viewIntent(context, destination, engine),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private fun homeUri(): String =
        BayaanDeepLinkRouter.toUri(DeepLinkDestination.Home) ?: "${BayaanDeepLinkRouter.SCHEME}://home"
}
