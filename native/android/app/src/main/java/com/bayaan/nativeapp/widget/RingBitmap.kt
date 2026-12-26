package com.bayaan.nativeapp.widget

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import kotlin.math.cos
import kotlin.math.sin

/**
 * Deterministic progress ring & 33-bead misbaha bitmap renderer for Android Glance widgets
 * (`TasbeehWidget` and `AdhkarWidget` CountPill), matching `origin/develop` `RingBitmap.kt`.
 */
object RingBitmap {
    /** Smooth arc progress ring for Adhkar session CountPill. */
    fun render(sizePx: Int, strokePx: Float, progress: Float, color: Int, trackColor: Int): Bitmap {
        val safeSize = sizePx.coerceAtLeast(1)
        val bmp = Bitmap.createBitmap(safeSize, safeSize, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val inset = strokePx / 2f
        val rect = RectF(inset, inset, safeSize - inset, safeSize - inset)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = strokePx
            strokeCap = Paint.Cap.ROUND
        }
        paint.color = trackColor
        canvas.drawArc(rect, 0f, 360f, false, paint)
        val sweep = 360f * progress.coerceIn(0f, 1f)
        if (sweep > 0f) {
            paint.color = color
            canvas.drawArc(rect, -90f, sweep, false, paint)
        }
        return bmp
    }

    /** A 33-bead circular misbaha ring where the first [filled] beads render in [color]. */
    fun beads(sizePx: Int, beads: Int, filled: Int, color: Int, trackColor: Int): Bitmap {
        val safeSize = sizePx.coerceAtLeast(1)
        val safeBeads = beads.coerceAtLeast(1)
        val bmp = Bitmap.createBitmap(safeSize, safeSize, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val dot = safeSize * 0.028f
        val radius = safeSize / 2f - dot * 1.2f
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
        for (i in 0 until safeBeads) {
            val angle = Math.toRadians(-90.0 + i * 360.0 / safeBeads)
            paint.color = if (i < filled) color else trackColor
            canvas.drawCircle(
                safeSize / 2f + (radius * cos(angle)).toFloat(),
                safeSize / 2f + (radius * sin(angle)).toFloat(),
                dot,
                paint,
            )
        }
        return bmp
    }
}
