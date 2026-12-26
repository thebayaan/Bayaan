package com.bayaan.nativeapp.widget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import androidx.core.graphics.PathParser
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.roundToInt

/**
 * Programmatic high-DPI vector & gradient bitmap renderer for all 12 `origin/develop`
 * Android Glance widget icons, scrims, and keyline borders (`bayaan_mark`, `widget_play`,
 * `widget_pause`, `widget_prev`, `widget_next`, `widget_reset`, `widget_sun`, `widget_moon`,
 * `widget_check_circle`, `widget_scrim`, `widget_scrim_ink`, `widget_keyline`).
 *
 * Coordinates, stroke widths, and gradient stops match `develop-ref/modules/bayaan-widgets/android/src/main/res/drawable/` XML vectors
 * verbatim without requiring external drawable resource coupling.
 */
object WidgetGlyphBitmaps {
    private val cache = ConcurrentHashMap<String, Bitmap>()

    fun clearCache() {
        cache.clear()
    }

    private fun px(context: Context, dp: Int): Int =
        maxOf(1, (dp * context.resources.displayMetrics.density).roundToInt())

    private fun cached(key: String, widthPx: Int, heightPx: Int, draw: (Canvas, Float, Float) -> Unit): Bitmap =
        cache.getOrPut(key) {
            val w = widthPx.coerceAtLeast(1)
            val h = heightPx.coerceAtLeast(1)
            Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also { bmp ->
                draw(Canvas(bmp), w.toFloat(), h.toFloat())
            }
        }

    /** 12-ray Bayaan starburst matching `bayaan_mark.xml` (viewport 600×500, stroke 36, `#E6FFFFFF`). */
    fun bayaanMark(context: Context, heightDp: Int, colorArgb: Int = 0xE6FFFFFF.toInt()): Bitmap {
        val hPx = px(context, heightDp)
        val wPx = maxOf(1, (hPx * 6f / 5f).roundToInt())
        return cached("mark:$wPx:$hPx:$colorArgb", wPx, hPx) { canvas, w, h ->
            val sx = w / 600f
            val sy = h / 500f
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = colorArgb
                style = Paint.Style.STROKE
                strokeWidth = 36f * minOf(sx, sy)
                strokeCap = Paint.Cap.BUTT
            }
            val cx = 299f * sx
            val cy = 293f * sy
            val rays = arrayOf(
                299f to 8f, 299f to 495f, 12f to 293f, 586f to 293f,
                190f to 30f, 409f to 30f, 96f to 92f, 498f to 92f,
                37f to 180f, 564f to 180f, 159f to 437f, 442f to 433f,
            )
            for ((rx, ry) in rays) {
                canvas.drawLine(cx, cy, rx * sx, ry * sy, paint)
            }
        }
    }

    /** Solid play triangle matching `widget_play.xml` (`M8,5.5v13l11,-6.5z`, viewport 24×24). */
    fun play(context: Context, sizeDp: Int, colorArgb: Int): Bitmap {
        val sPx = px(context, sizeDp)
        return cached("play:$sPx:$colorArgb", sPx, sPx) { canvas, w, h ->
            val s = minOf(w, h) / 24f
            val path = Path().apply {
                moveTo(8f * s, 5.5f * s)
                lineTo(8f * s, 18.5f * s)
                lineTo(19f * s, 12f * s)
                close()
            }
            canvas.drawPath(path, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = colorArgb
                style = Paint.Style.FILL
            })
        }
    }

    /** Solid pause bars matching `widget_pause.xml` (`M7,5h3.5v14H7z M13.5,5H17v14h-3.5z`). */
    fun pause(context: Context, sizeDp: Int, colorArgb: Int): Bitmap {
        val sPx = px(context, sizeDp)
        return cached("pause:$sPx:$colorArgb", sPx, sPx) { canvas, w, h ->
            val s = minOf(w, h) / 24f
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = colorArgb
                style = Paint.Style.FILL
            }
            canvas.drawRect(7f * s, 5f * s, 10.5f * s, 19f * s, paint)
            canvas.drawRect(13.5f * s, 5f * s, 17f * s, 19f * s, paint)
        }
    }

    /** Chevron previous matching `widget_prev.xml`. */
    fun prev(context: Context, sizeDp: Int, colorArgb: Int): Bitmap {
        val sPx = px(context, sizeDp)
        return cached("prev:$sPx:$colorArgb", sPx, sPx) { canvas, w, h ->
            val s = minOf(w, h) / 24f
            val path = Path().apply {
                moveTo(15.41f * s, 7.41f * s)
                lineTo(14f * s, 6f * s)
                lineTo(8f * s, 12f * s)
                lineTo(14f * s, 18f * s)
                lineTo(15.41f * s, 16.59f * s)
                lineTo(10.83f * s, 12f * s)
                close()
            }
            canvas.drawPath(path, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = colorArgb
                style = Paint.Style.FILL
            })
        }
    }

    /** Chevron next matching `widget_next.xml`. */
    fun next(context: Context, sizeDp: Int, colorArgb: Int): Bitmap {
        val sPx = px(context, sizeDp)
        return cached("next:$sPx:$colorArgb", sPx, sPx) { canvas, w, h ->
            val s = minOf(w, h) / 24f
            val path = Path().apply {
                moveTo(10f * s, 6f * s)
                lineTo(8.59f * s, 7.41f * s)
                lineTo(13.17f * s, 12f * s)
                lineTo(8.59f * s, 16.59f * s)
                lineTo(10f * s, 18f * s)
                lineTo(16f * s, 12f * s)
                close()
            }
            canvas.drawPath(path, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = colorArgb
                style = Paint.Style.FILL
            })
        }
    }

    /** Circular reset arrow matching `widget_reset.xml` verbatim (viewport 24×24). */
    fun reset(context: Context, sizeDp: Int, colorArgb: Int): Bitmap {
        val sPx = px(context, sizeDp)
        return cached("reset:$sPx:$colorArgb", sPx, sPx) { canvas, w, h ->
            drawVector24(canvas, w, h, WIDGET_RESET_PATH, colorArgb)
        }
    }

    /** 8-ray morning sun matching `widget_sun.xml` (viewport 24×24, stroke 2.2 round). */
    fun sun(context: Context, sizeDp: Int, colorArgb: Int): Bitmap {
        val sPx = px(context, sizeDp)
        return cached("sun:$sPx:$colorArgb", sPx, sPx) { canvas, w, h ->
            val s = minOf(w, h) / 24f
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = colorArgb
                style = Paint.Style.STROKE
                strokeWidth = 2.2f * s
                strokeCap = Paint.Cap.ROUND
            }
            canvas.drawCircle(12f * s, 12f * s, 4f * s, paint)
            canvas.drawLine(12f * s, 2.5f * s, 12f * s, 5f * s, paint)
            canvas.drawLine(12f * s, 19f * s, 12f * s, 21.5f * s, paint)
            canvas.drawLine(2.5f * s, 12f * s, 5f * s, 12f * s, paint)
            canvas.drawLine(19f * s, 12f * s, 21.5f * s, 12f * s, paint)
            canvas.drawLine(5.3f * s, 5.3f * s, 7.1f * s, 7.1f * s, paint)
            canvas.drawLine(16.9f * s, 16.9f * s, 18.7f * s, 18.7f * s, paint)
            canvas.drawLine(5.3f * s, 18.7f * s, 7.1f * s, 16.9f * s, paint)
            canvas.drawLine(16.9f * s, 7.1f * s, 18.7f * s, 5.3f * s, paint)
        }
    }

    /** Crescent moon matching `widget_moon.xml` verbatim (viewport 24×24). */
    fun moon(context: Context, sizeDp: Int, colorArgb: Int): Bitmap {
        val sPx = px(context, sizeDp)
        return cached("moon:$sPx:$colorArgb", sPx, sPx) { canvas, w, h ->
            drawVector24(canvas, w, h, WIDGET_MOON_PATH, colorArgb)
        }
    }

    /** Completed checkmark circle matching `widget_check_circle.xml` verbatim (viewport 24×24). */
    fun checkCircle(context: Context, sizeDp: Int, colorArgb: Int): Bitmap {
        val sPx = px(context, sizeDp)
        return cached("check:$sPx:$colorArgb", sPx, sPx) { canvas, w, h ->
            drawVector24(canvas, w, h, WIDGET_CHECK_CIRCLE_PATH, colorArgb, fillType = Path.FillType.EVEN_ODD)
        }
    }

    private fun drawVector24(
        canvas: Canvas,
        w: Float,
        h: Float,
        pathData: String,
        colorArgb: Int,
        fillType: Path.FillType = Path.FillType.WINDING,
    ) {
        val path = PathParser.createPathFromPathData(pathData) ?: return
        path.fillType = fillType
        val matrix = Matrix().apply { setScale(w / 24f, h / 24f) }
        path.transform(matrix)
        canvas.drawPath(
            path,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = colorArgb
                style = Paint.Style.FILL
            },
        )
    }

    private const val WIDGET_MOON_PATH =
        "M12.34,2.02C6.59,1.82 2,6.42 2,12c0,5.52 4.48,10 10,10c3.71,0 6.93,-2.02 8.66,-5.02C13.15,16.73 8.57,8.55 12.34,2.02z"
    private const val WIDGET_RESET_PATH =
        "M17.65,6.35C16.2,4.9 14.21,4 12,4c-4.42,0 -7.99,3.58 -7.99,8s3.57,8 7.99,8c3.73,0 6.84,-2.55 7.73,-6h-2.08c-0.82,2.33 -3.04,4 -5.65,4 -3.31,0 -6,-2.69 -6,-6s2.69,-6 6,-6c1.66,0 3.14,0.69 4.22,1.78L13,11h7V4l-2.35,2.35z"
    private const val WIDGET_CHECK_CIRCLE_PATH =
        "M12,2C6.48,2 2,6.48 2,12s4.48,10 10,10 10,-4.48 10,-10S17.52,2 12,2zM10,17l-5,-5 1.41,-1.41L10,14.17l7.59,-7.59L19,8l-9,9z"

    /** Vertical black scrim matching `widget_scrim.xml` (`#B3000000 -> #33000000 -> #00000000`). */
    fun scrim(context: Context): Bitmap {
        val h = px(context, 120)
        return cached("scrim:$h", 4, h) { canvas, w, height ->
            val paint = Paint().apply {
                shader = LinearGradient(
                    0f, height, 0f, 0f,
                    intArrayOf(0xB3000000.toInt(), 0x33000000, 0x00000000),
                    floatArrayOf(0f, 0.5f, 1f),
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawRect(0f, 0f, w, height, paint)
        }
    }

    /** Vertical ink scrim matching `widget_scrim_ink.xml` (`#EB0B1E26 -> #660B1E26 -> #000B1E26`). */
    fun scrimInk(context: Context): Bitmap {
        val h = px(context, 120)
        return cached("scrimInk:$h", 4, h) { canvas, w, height ->
            val paint = Paint().apply {
                shader = LinearGradient(
                    0f, height, 0f, 0f,
                    intArrayOf(0xEB0B1E26.toInt(), 0x660B1E26, 0x000B1E26),
                    floatArrayOf(0f, 0.5f, 1f),
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawRect(0f, 0f, w, height, paint)
        }
    }

    /** Hairline keyline border matching `widget_keyline.xml` (1dp `#2EFFFFFF`, rounded corners). */
    fun keyline(context: Context, sizeDp: Int, cornerDp: Int): Bitmap {
        val sPx = px(context, sizeDp)
        val cPx = px(context, cornerDp).toFloat()
        val strokePx = maxOf(1f, context.resources.displayMetrics.density)
        return cached("keyline:$sPx:$cornerDp", sPx, sPx) { canvas, w, h ->
            val half = strokePx / 2f
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = 0x2EFFFFFF
                style = Paint.Style.STROKE
                strokeWidth = strokePx
            }
            canvas.drawRoundRect(RectF(half, half, w - half, h - half), cPx, cPx, paint)
        }
    }
}
