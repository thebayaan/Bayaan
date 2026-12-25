package com.bayaan.nativeapp.data.bootstrap

import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId

/**
 * The bundled files that [rewayah] and [script] need beside the core ones, by their paths in the manifest. Without
 * them a reader who chose Warsh would first see Hafs.
 */
internal fun bundledFilesOf(rewayah: RewayahId, script: MushafScript): Set<String> = buildSet {
    if (rewayah != RewayahId.HAFS) {
        val name = rewayah.wordsDbFilename.removePrefix("dk_words_").removeSuffix(".db")
        val folder = "databases/mushaf/digitalkhatt"
        add("$folder/dk_words_$name.db")
        add("$folder/$name-diff.json")
        add("$folder/$name-basmala.json")
    }
    when (script) {
        MushafScript.INDO_PAK -> add("fonts/DigitalKhattIndoPak.otf")
        MushafScript.QCF_V1, MushafScript.QCF_V2 -> {
            add("databases/mushaf/qcf/qpc-quran-script.db")
            add("databases/mushaf/qcf/qpc-mushaf-layout.db")
        }
        else -> Unit
    }
}
