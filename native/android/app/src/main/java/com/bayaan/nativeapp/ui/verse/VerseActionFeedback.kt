package com.bayaan.nativeapp.ui.verse

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.view.HapticFeedbackConstants
import android.view.View
import android.widget.Toast
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.study.SelectionProblem

/** The light tap RN gives on every action of the menu. */
internal fun View.lightTap() {
    performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
}

internal fun Context.showNothingSaved(strings: BayaanStrings) {
    Toast.makeText(
        this,
        strings.get("sheets:selectionFailure.nothingDoneRetry.saved", "Nothing was saved. Please try again."),
        Toast.LENGTH_LONG,
    ).show()
}

/** Says why nothing was [done] ("copied" or "shared"). */
internal fun Context.showSelectionProblem(
    problem: SelectionProblem,
    done: String,
    rewayahLabel: String,
    strings: BayaanStrings,
) {
    val rewayah = mapOf("rewayah" to rewayahLabel)
    val lines = when (problem) {
        SelectionProblem.UNNUMBERED -> listOf(
            strings.format(
                "sheets:selectionFailure.unnumbered",
                rewayah,
                fallback = "Not a numbered verse in $rewayahLabel",
            ),
            strings.get("sheets:selectionFailure.nothingDone.$done", "Nothing was $done."),
        )
        SelectionProblem.LOAD_FAILED -> listOf(
            strings.format(
                "sheets:selectionFailure.loadFailed",
                rewayah,
                fallback = "Couldn't load the $rewayahLabel text",
            ),
            strings.get(
                "sheets:selectionFailure.nothingDoneRetry.$done",
                "Nothing was $done. Please try again.",
            ),
        )
    }
    Toast.makeText(this, lines.joinToString("\n"), Toast.LENGTH_LONG).show()
}

internal fun copyPlainTextToClipboard(context: Context, text: String) {
    val manager = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
    manager.setPrimaryClip(ClipData.newPlainText("Bayaan Quran Verse", text))
}
