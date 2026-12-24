package com.bayaan.nativeapp.analytics

import android.util.Log
import java.io.File
import java.io.FileOutputStream
import java.io.IOException

/** What a telemetry POST means for the data it carried. */
internal enum class DeliveryResult {
    ACCEPTED,

    /** The server will never take it: drop it. */
    REJECTED,

    /** No connection, a rate limit or a server fault: keep it for a later flush. */
    RETRY,
}

/** Posts [body] and logs every outcome other than acceptance. Never throws. */
internal fun AnalyticsHttpTransport.deliver(
    logTag: String,
    url: String,
    headers: Map<String, String>,
    contentType: String,
    body: ByteArray,
): DeliveryResult {
    val status = try {
        post(url = url, headers = headers, contentType = contentType, body = body)
    } catch (err: Throwable) {
        Log.w(logTag, "Delivery failed; kept for a later flush", err)
        return DeliveryResult.RETRY
    }
    val result = when (status) {
        in 200..299 -> DeliveryResult.ACCEPTED
        408, 429, in 500..599 -> DeliveryResult.RETRY
        else -> DeliveryResult.REJECTED
    }
    if (result != DeliveryResult.ACCEPTED) Log.w(logTag, "Server answered $status ($result)")
    return result
}

/** Replaces this file in one step, so a process killed half way leaves the old content. */
internal fun File.writeAtomically(bytes: ByteArray) {
    parentFile?.mkdirs()
    val temp = File(parentFile, "$name.tmp")
    FileOutputStream(temp).use { out ->
        out.write(bytes)
        out.fd.sync()
    }
    if (!temp.renameTo(this)) {
        temp.delete()
        throw IOException("Could not replace $name")
    }
}
