package com.bayaan.nativeapp.ui.mushaf

/** Share of the content box that Rust's line takes (`QCFPageLayout.ts:QCF_LINE_WIDTH_RATIO`). */
internal const val QCF_LINE_WIDTH_RATIO = 1f - (2f * 400f) / 17000f

/** The box handed to Rust's layout, in dp from the canvas' left edge, and the line it makes. */
internal data class QcfContentBox(val leftDp: Float, val widthDp: Float, val lineWidthDp: Float)

/**
 * The content box of a canvas [canvasWidthDp] wide whose line covers the same block as a
 * DigitalKhatt line, so that switching fonts keeps the text in place. Rust takes its margins
 * inside the box, so the box starts a little outside the canvas.
 */
internal fun qcfContentBox(canvasWidthDp: Float): QcfContentBox {
    val lineWidth = (canvasWidthDp - MUSHAF_CANVAS_PAD_H_DP * 2f).coerceAtLeast(1f)
    val width = lineWidth / QCF_LINE_WIDTH_RATIO
    return QcfContentBox(
        leftDp = MUSHAF_CANVAS_PAD_H_DP - (width - lineWidth) * 0.5f,
        widthDp = width,
        lineWidthDp = lineWidth,
    )
}
