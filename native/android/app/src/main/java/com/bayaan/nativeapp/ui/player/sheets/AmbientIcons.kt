package com.bayaan.nativeapp.ui.player.sheets

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiAmbientSoundId

/**
 * Exact 8 custom 40×40 Ambient Sound vector icons ported 1:1 from
 * `develop-ref/components/sheets/AmbientSoundsPanel.tsx:197-440`
 * (`none`, `rain`, `forest`, `ocean`, `stream`, `thunder`, `fireplace`, `wind`).
 */
@Composable
internal fun AmbientSoundIcon(
    soundId: FfiAmbientSoundId?,
    color: Color,
    modifier: Modifier = Modifier,
    size: Dp = 34.dp,
) {
    Canvas(modifier = modifier.size(size)) {
        val s = minOf(this.size.width, this.size.height) / 40f
        val fill = color.copy(alpha = 0.12f)
        val fillDeep = color.copy(alpha = 0.25f)

        when (soundId) {
            null -> {
                // `none`: circle r=14 strokeWidth=1.5 opacity=0.4 + diagonal slash (10,10)-(30,30)
                val muted = color.copy(alpha = 0.40f)
                drawCircle(
                    color = muted,
                    radius = 14f * s,
                    center = Offset(20f * s, 20f * s),
                    style = Stroke(width = 1.5f * s),
                )
                drawLine(
                    color = muted,
                    start = Offset(10f * s, 10f * s),
                    end = Offset(30f * s, 30f * s),
                    strokeWidth = 1.5f * s,
                    cap = StrokeCap.Round,
                )
            }

            FfiAmbientSoundId.RAIN -> {
                // 3 vertical rounded rain streaks (strokeWidth=4) + 3 solid drops (r=3)
                drawLine(fill, Offset(12f * s, 6f * s), Offset(12f * s, 24f * s), 4f * s, StrokeCap.Round)
                drawLine(fillDeep, Offset(20f * s, 4f * s), Offset(20f * s, 28f * s), 4f * s, StrokeCap.Round)
                drawLine(fill, Offset(28f * s, 8f * s), Offset(28f * s, 22f * s), 4f * s, StrokeCap.Round)
                drawCircle(color, radius = 3f * s, center = Offset(12f * s, 30f * s))
                drawCircle(color, radius = 3f * s, center = Offset(20f * s, 34f * s))
                drawCircle(color, radius = 3f * s, center = Offset(28f * s, 28f * s))
            }

            FfiAmbientSoundId.FOREST -> {
                // 5 vertical rounded tree trunks varying heights & opacities
                drawRoundRect(fill, Offset(4f * s, 12f * s), Size(5f * s, 24f * s), CornerRadius(2.5f * s))
                drawRoundRect(fillDeep, Offset(12f * s, 6f * s), Size(5f * s, 30f * s), CornerRadius(2.5f * s))
                drawRoundRect(color.copy(alpha = 0.70f), Offset(20f * s, 10f * s), Size(5f * s, 26f * s), CornerRadius(2.5f * s))
                drawRoundRect(fill, Offset(28f * s, 14f * s), Size(5f * s, 22f * s), CornerRadius(2.5f * s))
                drawRoundRect(fillDeep.copy(alpha = 0.125f), Offset(35f * s, 18f * s), Size(3f * s, 18f * s), CornerRadius(1.5f * s))
            }

            FfiAmbientSoundId.OCEAN -> {
                // 3 concentric upward wave arcs (r=14,10,6) + sun circle (20,12,r=5) + inner arc (r=2.5)
                val waves = arrayOf(
                    Triple(14f, 30f, fill),
                    Triple(10f, 32f, fillDeep),
                    Triple(6f, 34f, color.copy(alpha = 0.50f)),
                )
                for ((r, yBase, waveColor) in waves) {
                    val arcPath = Path().apply {
                        arcTo(
                            rect = Rect(
                                left = (20f - r) * s,
                                top = (yBase - r) * s,
                                right = (20f + r) * s,
                                bottom = (yBase + r) * s,
                            ),
                            startAngleDegrees = 180f,
                            sweepAngleDegrees = 180f,
                            forceMoveTo = true,
                        )
                        close()
                    }
                    drawPath(arcPath, color = waveColor)
                }
                drawCircle(
                    color = color,
                    radius = 5f * s,
                    center = Offset(20f * s, 12f * s),
                    style = Stroke(width = 1.5f * s),
                )
                val innerSun = Path().apply {
                    arcTo(
                        rect = Rect(17.5f * s, 9.5f * s, 22.5f * s, 14.5f * s),
                        startAngleDegrees = 180f,
                        sweepAngleDegrees = 180f,
                        forceMoveTo = true,
                    )
                    close()
                }
                drawPath(innerSun, color = fill)
            }

            FfiAmbientSoundId.STREAM -> {
                // 3 sinuous cubic Bezier water streams (`M{x} 4 c12 4 12 12 0 16 s0 12 12 16`)
                val streams = arrayOf(
                    Triple(8f, 6f, fillDeep),
                    Triple(20f, 6f, fill),
                    Triple(14f, 2f, color.copy(alpha = 0.60f)),
                )
                for ((xOff, width, streamColor) in streams) {
                    val path = Path().apply {
                        moveTo(xOff * s, 4f * s)
                        cubicTo(
                            (xOff + 12f) * s, 8f * s,
                            (xOff + 12f) * s, 16f * s,
                            xOff * s, 20f * s,
                        )
                        cubicTo(
                            (xOff - 12f) * s, 24f * s,
                            xOff * s, 32f * s,
                            (xOff + 12f) * s, 36f * s,
                        )
                    }
                    drawPath(
                        path = path,
                        color = streamColor,
                        style = Stroke(width = width * s, cap = StrokeCap.Round),
                    )
                }
            }

            FfiAmbientSoundId.THUNDER -> {
                // Lightning polygon + 3 spark lines
                val bolt = Path().apply {
                    moveTo(20f * s, 2f * s)
                    lineTo(24f * s, 16f * s)
                    lineTo(32f * s, 16f * s)
                    lineTo(18f * s, 26f * s)
                    lineTo(22f * s, 38f * s)
                    lineTo(8f * s, 22f * s)
                    lineTo(16f * s, 22f * s)
                    close()
                }
                drawPath(bolt, color = color.copy(alpha = 0.70f))
                drawLine(color.copy(alpha = 0.40f), Offset(30f * s, 6f * s), Offset(34f * s, 4f * s), 1.5f * s, StrokeCap.Round)
                drawLine(color.copy(alpha = 0.30f), Offset(32f * s, 12f * s), Offset(37f * s, 11f * s), 1.5f * s, StrokeCap.Round)
                drawLine(color.copy(alpha = 0.30f), Offset(6f * s, 28f * s), Offset(2f * s, 30f * s), 1.5f * s, StrokeCap.Round)
            }

            FfiAmbientSoundId.FIREPLACE -> {
                // 3 layered flame triangles + 2 horizontal rounded logs
                val flames = arrayOf(
                    Triple(2f, 8f, fill),
                    Triple(8f, 5f, fillDeep),
                    Triple(14f, 3f, color.copy(alpha = 0.50f)),
                )
                for ((topY, halfW, flameColor) in flames) {
                    val tri = Path().apply {
                        moveTo(20f * s, topY * s)
                        lineTo((20f + halfW) * s, 22f * s)
                        lineTo((20f - halfW) * s, 22f * s)
                        close()
                    }
                    drawPath(tri, color = flameColor)
                }
                drawRoundRect(color.copy(alpha = 0.15f), Offset(10f * s, 26f * s), Size(20f * s, 4f * s), CornerRadius(2f * s))
                drawRoundRect(color.copy(alpha = 0.10f), Offset(8f * s, 32f * s), Size(24f * s, 4f * s), CornerRadius(2f * s))
            }

            FfiAmbientSoundId.WIND -> {
                // 5 horizontal rounded gusts
                drawLine(color, Offset(4f * s, 10f * s), Offset(20f * s, 10f * s), 2f * s, StrokeCap.Round)
                drawLine(fillDeep, Offset(10f * s, 16f * s), Offset(32f * s, 16f * s), 3f * s, StrokeCap.Round)
                drawLine(color.copy(alpha = 0.70f), Offset(6f * s, 22f * s), Offset(36f * s, 22f * s), 4f * s, StrokeCap.Round)
                drawLine(fillDeep, Offset(12f * s, 28f * s), Offset(30f * s, 28f * s), 2.5f * s, StrokeCap.Round)
                drawLine(color.copy(alpha = 0.40f), Offset(8f * s, 34f * s), Offset(18f * s, 34f * s), 1.5f * s, StrokeCap.Round)
            }
        }
    }
}
