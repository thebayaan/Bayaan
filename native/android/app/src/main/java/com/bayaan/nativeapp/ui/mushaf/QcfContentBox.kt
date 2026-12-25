package com.bayaan.nativeapp.ui.mushaf

/** Share of the content box that Rust's line takes (`QCFPageLayout.ts:QCF_LINE_WIDTH_RATIO`). */
internal const val QCF_LINE_WIDTH_RATIO = 1f - (2f * 400f) / 17000f

/** The box handed to Rust's layout, in dp from the canvas' left edge, and the line it makes. */
internal data class QcfContentBox(val leftDp: Float, val widthDp: Float, val lineWidthDp: Float) {
    val lineLeftDp: Float get() = leftDp + (widthDp - lineWidthDp) / 2f
}

/**
 * The content box of a canvas [canvasWidthDp] wide. Rust takes its margins inside the box, so its line covers
 * the same block as a DigitalKhatt line, and switching fonts keeps the text in place.
 */
internal fun qcfContentBox(canvasWidthDp: Float): QcfContentBox {
    val width = canvasWidthDp.coerceAtLeast(1f)
    return QcfContentBox(leftDp = 0f, widthDp = width, lineWidthDp = width * QCF_LINE_WIDTH_RATIO)
}
