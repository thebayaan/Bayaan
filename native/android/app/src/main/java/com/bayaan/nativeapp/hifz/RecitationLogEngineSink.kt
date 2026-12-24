package com.bayaan.nativeapp.hifz

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.models.RecitationShownFlag
import com.bayaan.core.models.RecitationTakeRecord

/** Keeps takes and dismissals in the log on the phone (`RecitationLogDatabase.ts`). Not for the main thread. */
internal class RecitationLogEngineSink(
    private val engineProvider: () -> BayaanEngine,
) : RecitationLogSink {
    override fun logRecitationTakeV4(take: RecitationTakeRecord): Boolean =
        engineProvider().logRecitationTakeV4(take)

    override fun dismissRecitationWord(
        takeId: String,
        surah: Int,
        ayah: Int,
        wordPosition1Based: Int,
        added: Boolean,
    ): Boolean = engineProvider().dismissRecitationWord(
        takeId = takeId,
        surah = surah.toUShort(),
        ayah = ayah.toUShort(),
        word = wordPosition1Based.toUShort(),
        added = added,
    )

    override fun dismissRecitationFlag(flag: RecitationShownFlag): Boolean {
        engineProvider().dismissRecitationFlag(flag)
        return true
    }

    override fun listDismissedRecitationFlags(): List<String> =
        engineProvider().listDismissedRecitationFlags()
}
